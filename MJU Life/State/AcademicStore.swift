import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class AcademicStore {
    let inbox = Inbox()
    let applications = ApplicationCache()
    private let storage: StudentStorage
    @ObservationIgnored private var client = AcademicClient()
    @ObservationIgnored private var loginClient: AcademicClient?
    let updates = RefreshCoordinator()
    private var archive: StudentArchive?
    private(set) var student = AcademicClient(portal: .student)

    func studentCredentials() async throws -> Credentials {
        guard !isExample, let username else { throw CampusError.expired }
        let current = try await storage.credentials()
        guard current.username == username else { throw CampusError.expired }
        return current
    }

    private(set) var username: String?
    private(set) var busy = false
    private(set) var restored = false
    private(set) var isExample = false
    private(set) var needsLogin = false
    private(set) var captcha: Data?
    var message: String?

    var schedule: AcademicSchedule? { archive?.result.schedule }
    var options: AcademicOptions? { archive?.result.options }
    var isSignedIn: Bool { username != nil }

    init(storage: StudentStorage = StudentStorage()) { self.storage = storage }

    func restore() async {
        guard !restored, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if let (name, archive) = try await storage.restore() {
                username = name
                var restoredArchive = archive
                if restoredArchive?.result.schedule.courseColors == nil {
                    restoredArchive?.result.schedule.assignCourseColors()
                }
                self.archive = restoredArchive
            }
            applications.restore(owner: username)
            inbox.restore(owner: username, persistent: true)
            restored = true
        } catch { message = CampusError.localStorage.localizedDescription }
    }

    var grades: [Grade]? { archive?.result.grades }
    private(set) var gradeError: String?

    @ObservationIgnored private(set) var lastGradeResult: RefreshOutcome = .skipped

    func loadGrades() async {
        guard !busy else { return }
        lastGradeResult = .skipped
        guard !isExample, !Task.isCancelled, archive != nil else { return }
        busy = true
        defer { busy = false }
        await updateGrades()
    }

    // Called under the same busy flag as schedule writes, so neither cache overwrites the other.
    private func updateGrades() async {
        guard var next = archive, !Task.isCancelled else { return }
        gradeError = nil
        lastGradeResult = .failed
        do {
            let term = next.result.schedule.term
            let rows = try await client.grades(storage.credentials(), term: term)
            try Task.checkCancellation()
            let messages = GradeChanges.messages(from: next.result.grades, to: rows, term: term)
            next.result.grades = rows
            try await storage.save(next, newLogin: nil)
            archive = next
            lastGradeResult = .success
            if !messages.isEmpty { inbox.append(messages) }
        } catch { if !Task.isCancelled { gradeError = Self.explain(error) } }
    }

    func term(year: Int, semester: Semester) -> Term {
        var term = Term(year: year, semester: semester)
        if let current = schedule?.term, current.id == term.id { return current }
        term.start = archive?.startDates[term.id] ?? term.start
        return term
    }

    @discardableResult
    func login(username rawName: String, password: String, code: String = "") async -> Bool {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !name.isEmpty, !password.isEmpty else { return false }
        let credentials = Credentials(username: name, password: password)
        let attempt = loginClient ?? AcademicClient()
        let term = name == username && !isExample ? schedule?.term : nil
        loginClient = attempt
        return await load(
            client: attempt,
            credentials: credentials,
            isLogin: true,
            term: term,
            code: code
        )
    }

    func resetLogin() {
        guard !busy else { return }
        captcha = nil
        loginClient = nil
    }

    func reloadCaptcha() async {
        guard let loginClient, !busy else { return }
        busy = true
        defer { busy = false }
        do { captcha = try await loginClient.captcha() }
        catch { message = Self.explain(error) }
    }

    @discardableResult
    func refresh(term: Term? = nil) async -> Bool {
        guard isSignedIn, !busy, !isExample else { return false }
        lastGradeResult = .skipped
        do {
            busy = true
            let credentials = try await storage.credentials()
            busy = false
            return await load(client: client, credentials: credentials, isLogin: false,
                              term: term ?? schedule?.term, code: "")
        } catch {
            busy = false
            message = Self.explain(error)
            return false
        }
    }

    private func load(client: AcademicClient, credentials: Credentials, isLogin: Bool,
                      term: Term?, code: String) async -> Bool
    {
        busy = true
        message = nil
        defer { busy = false }
        do {
            var result = try await client.sync(credentials, term: term, code: code)
            try Task.checkCancellation()
            var next = archive.flatMap { !isExample && username == credentials.username ? $0 : nil }
                ?? StudentArchive(result: result)
            if next.result.schedule.term.id == result.schedule
                .term
                .id { result.grades = next.result.grades }
            next.store(result)
            try await storage.save(next, newLogin: isLogin ? credentials : nil)
            let previous = username == credentials.username && !isExample ? schedule : nil
            if isLogin {
                let center = UNUserNotificationCenter.current()
                if await center.notificationSettings().authorizationStatus == .notDetermined {
                    _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
                }
                applications.restore(owner: credentials.username)
                inbox.restore(owner: credentials.username, persistent: true)
            }
            inbox.append(ScheduleChanges.messages(from: previous, to: result.schedule))
            username = credentials.username
            if isLogin { student = client.studentSession() }
            self.client = client
            archive = next
            restored = true
            needsLogin = false
            isExample = false
            loginClient = nil
            captcha = nil
            await MorningGreeting.update(schedule: result.schedule)
            await updateGrades()
            return true
        } catch let challenge as CaptchaRequired {
            captcha = challenge.image
            loginClient = client
            needsLogin = true
            message = challenge.localizedDescription
        } catch {
            if let issue = error as? CampusError,
               [.verification, .rejected, .expired].contains(issue)
            {
                needsLogin = true
                captcha = nil
                loginClient = nil
            }
            if !Task.isCancelled { message = Self.explain(error) }
            if !isLogin && !needsLogin { await updateGrades() }
        }
        return false
    }

    func logout() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if !isExample {
                try await storage.clear()
                MorningGreeting.cancel()
                applications.restore(owner: nil)
            }
            client = AcademicClient()
            student = AcademicClient(portal: .student)
            loginClient = nil
            inbox.restore(owner: nil, persistent: !isExample)
            if !isExample { try? await KeychainStore.shared.remove(.emergency) }
            username = nil
            archive = nil
            gradeError = nil
            message = nil
            captcha = nil
            needsLogin = false
            isExample = false
        } catch { message = Self.explain(error) }
    }

    static func explain(_ error: Error) -> String {
        if let error = error as? CampusError { return error.localizedDescription }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost: return "网络已断开，请联网后再试。"
            case .timedOut: return "连接超时，请稍后重试。"
            default: return "暂时无法连接服务，请检查网络或稍后重试。"
            }
        }
        return "未能完成操作，请稍后重试。"
    }

    #if DEBUG
        func useGuestTestState() {
            restored = true
        }

        func showExample(_ value: AcademicSchedule) {
            guard !busy, !isSignedIn || isExample else { return }
            inbox.restore(owner: nil, persistent: false)
            username = "2026000000"
            let grades = try? [
                Grade([
                    "kcmc": "高等数学",
                    "kch": "MATH101",
                    "cj": "93",
                    "jd": "4.3",
                    "xf": "5",
                    "kcxzmc": "必修",
                    "khfsmc": "考试",
                ]),
                Grade([
                    "kcmc": "大学体育",
                    "kch": "PE102",
                    "cj": "优秀",
                    "jd": "4.0",
                    "xf": "1",
                    "kcxzmc": "必修",
                    "khfsmc": "考查",
                ])
            ]
            archive = StudentArchive(result: SyncResult(
                schedule: value,
                options: nil,
                grades: grades
            ))
            inbox.append([
                CampusMessage(
                    category: .course,
                    title: "调课 · 高等数学",
                    body: "原　第 5 周 周二 第 1–2 节\n现　第 5 周 周三 第 3–4 节"
                ),
                CampusMessage(
                    category: .exam,
                    title: "新增考试 · 大学英语",
                    body: "第 16 周 周二 09:00 · 教学楼 203"
                ),
                CampusMessage(category: .grade, title: "成绩公布 · 高等数学", body: "成绩 93 · 绩点 4.3"),
                CampusMessage(
                    category: .student,
                    title: "假期去向登记申请已通过",
                    body: "请按计划返校。",
                    unread: false
                ),
                CampusMessage(
                    category: .power,
                    title: "电量预警",
                    body: "宿舍剩余 28 度，请及时充值。",
                    unread: false
                ),
            ], notify: false)
            restored = true
            isExample = true
            message = nil
            needsLogin = false
        }
    #endif
}
