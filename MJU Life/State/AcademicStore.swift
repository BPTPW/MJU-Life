import Foundation
import Observation

@MainActor @Observable
final class AcademicStore {
    let inbox = Inbox()
    private let storage: StudentStorage
    @ObservationIgnored private var client = AcademicClient()
    @ObservationIgnored private var loginClient: AcademicClient?
    @ObservationIgnored private var lastAutomaticAttempt: Date?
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
                self.archive = archive
            }
            inbox.restore(owner: username, persistent: true)
            restored = true
        } catch { message = CampusError.localStorage.localizedDescription }
    }

    func automaticRefresh(enabled: Bool, now: Date = .now) async {
        guard restored, !busy, isSignedIn, !isExample, !needsLogin, enabled else { return }
        guard now.timeIntervalSince(lastAutomaticAttempt ?? .distantPast) >= 600,
              now.timeIntervalSince(schedule?.fetchedAt ?? .distantPast) >= 3600 else { return }
        lastAutomaticAttempt = now
        await refresh()
    }

    var grades: [Grade]? { archive?.result.grades }
    private(set) var gradeError: String?

    func loadGrades() async {
        guard !busy, !isExample, var next = archive else { return }
        busy = true
        gradeError = nil
        defer { busy = false }
        do {
            next.result.grades = try await client.grades(storage.credentials(), term: next.result.schedule.term)
            try Task.checkCancellation()
            try await storage.save(next, newLogin: nil)
            archive = next
        } catch { gradeError = Self.explain(error) }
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
            if next.result.schedule.term.id == result.schedule.term.id { result.grades = next.result.grades }
            next.store(result)
            try await storage.save(next, newLogin: isLogin ? credentials : nil)
            let previous = username == credentials.username && !isExample ? schedule : nil
            if isLogin { inbox.restore(owner: credentials.username, persistent: true) }
            inbox.append(ScheduleChanges.messages(from: previous, to: result.schedule))
            username = credentials.username
            if isLogin { student = AcademicClient(portal: .student) }
            self.client = client
            archive = next
            restored = true
            needsLogin = false
            isExample = false
            loginClient = nil
            captcha = nil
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
        }
        return false
    }

    func logout() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if !isExample { try await storage.clear() }
            client = AcademicClient()
            student = AcademicClient(portal: .student)
            loginClient = nil
            inbox.restore(owner: nil, persistent: !isExample)
            if !isExample { try? await KeychainStore.shared.remove(.emergency) }
            username = nil
            archive = nil
            message = nil
            captcha = nil
            needsLogin = false
            lastAutomaticAttempt = nil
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
            archive = StudentArchive(result: SyncResult(schedule: value, options: nil))
            restored = true
            isExample = true
            message = nil
            needsLogin = false
        }
    #endif
}
