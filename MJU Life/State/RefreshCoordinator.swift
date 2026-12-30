import BackgroundTasks
import Observation
import UserNotifications

@Observable @MainActor
final class RefreshCoordinator {
    nonisolated static let identifier = "cn.bptpw.MJU-Life.refresh"
    private(set) var running = false
    private(set) var failure: String?
    private(set) var manualSuccess = 0
    private(set) var manualFailure = 0
    #if DEBUG
        let history = RefreshHistory()
    #endif

    private var started = false
    private var attempted: Date?

    nonisolated static func interval(fastUntil: Date?, now: Date) -> TimeInterval {
        (fastUntil ?? .distantPast) > now ? 900 : 3600
    }

    static var automatic: Bool {
        UserDefaults.standard.object(forKey: "automaticRefresh") as? Bool ?? true
    }

    static func schedule(_ inbox: Inbox, respectLastSuccess: Bool = false) {
        let scheduler = BGTaskScheduler.shared
        guard automatic else {
            scheduler.cancel(taskRequestWithIdentifier: identifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        let start = respectLastSuccess ? inbox.lastSuccess ?? .now : .now
        let next = start.addingTimeInterval(interval(fastUntil: inbox.fastUntil, now: .now))
        request.earliestBeginDate = max(next, Date.now.addingTimeInterval(60))
        try? scheduler.submit(request)
    }

    func foreground(_ academic: AcademicStore, _ life: LifeStore) async {
        await academic.restore()
        await life.restoreToken()
        guard !Task.isCancelled, !life.ephemeral, !academic.isExample, academic.restored else { return }
        if academic.isSignedIn || life.power != nil {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
        }
        guard !Task.isCancelled else { return }
        academic.inbox.updateBadge()
        if Self.automatic { Self.schedule(academic.inbox, respectLastSuccess: true) }
        let first = !started
        started = true
        var entering = true
        while !Task.isCancelled {
            let now = Date.now
            let interval = Self.interval(fastUntil: academic.inbox.fastUntil, now: now)
            let due = now.timeIntervalSince(academic.inbox.lastSuccess ?? .distantPast) >= interval
            // Only throttle retries while the app stays open. Every entry still requires an overdue sync.
            let retryAllowed = entering || now.timeIntervalSince(attempted ?? .distantPast) >= 300
            if Self.automatic && due && retryAllowed {
                let source: RefreshSource = entering ? (first ? .launch : .foreground) : .timer
                await refresh(academic, life, source: source)
            }
            entering = false
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    private func begin(_ source: RefreshSource) -> UUID {
        let id = UUID()
        #if DEBUG
            history.begin(id, source: source)
        #endif
        return id
    }

    private func finish(
        _ id: UUID, source: RefreshSource, results: [String: RefreshOutcome], cancelled: Bool = false
    ) {
        let stopped = cancelled || Task.isCancelled
        let success = results.values.contains(.success)
        let failed = results.values.contains(where: \.isFailure)
        #if DEBUG
            let status = stopped ? "已取消" : failed ? (success ? "部分失败" : "失败") : success ? "成功" : "已跳过"
            history.finish(id, status: status, results: results)
        #endif
        guard source.manual, !stopped else { return }
        if failed { manualFailure += 1 } else if success { manualSuccess += 1 }
    }

    func refresh(_ academic: AcademicStore, _ life: LifeStore, source: RefreshSource) async {
        guard !running, !life.ephemeral, !academic.isExample else { return }
        running = true
        let id = begin(source)
        defer { running = false }
        await academic.restore()
        guard !academic.isExample, !Task.isCancelled else {
            finish(id, source: source, results: [:], cancelled: true)
            return
        }
        guard academic.restored else {
            failure = "无法读取本机账户"
            finish(id, source: source, results: ["读取本机账户": .failed])
            return
        }
        attempted = .now
        let user = academic.username
        let client = academic.student
        let room = life.power?.room
        async let timetable = refreshSchedule(academic)
        async let student = refreshNotices(academic, client)
        async let electricity = refreshPower(life, room)
        async let laundry = life.refreshLaundry()
        let (schedule, notice, power, washer) = await (timetable, student, electricity, laundry)
        guard user == academic.username, client === academic.student, !Task.isCancelled else {
            finish(id, source: source, results: [:], cancelled: true)
            return
        }
        var details = schedule
        details["学工消息"] = user == nil ? .signedOut : notice == nil ? .success : .failed
        details["宿舍余电"] = room == nil ? .unbound : power == nil ? .success : .failed
        details["小依洗衣"] = washer.map { $0 ? RefreshOutcome.success : .failed } ?? .unbound
        let results = details.filter { $0.value.isFailure }.keys.sorted()
        failure = results.isEmpty ? nil : results.joined(separator: "、") + "未更新，已保留本机数据。"
        if results.isEmpty && !schedule.values.contains(.skipped) { academic.inbox.refreshed(at: .now) }
        Self.schedule(academic.inbox)
        finish(id, source: source, results: details)
    }

    private func refreshSchedule(_ academic: AcademicStore) async -> [String: RefreshOutcome] {
        guard academic.isSignedIn else { return ["课表与考试": .signedOut, "成绩": .signedOut] }
        guard !academic.needsLogin else { return ["教务登录": .loginRequired] }
        guard !academic.busy else { return ["课表与考试": .skipped, "成绩": .skipped] }
        let updated = await academic.refresh()
        return academicResults(academic, updated: updated)
    }

    private func academicResults(_ academic: AcademicStore, updated: Bool) -> [String: RefreshOutcome] {
        if academic.needsLogin { return ["教务登录": .loginRequired] }
        return [
            "课表与考试": updated ? .success : .failed, "成绩": academic.lastGradeResult,
        ]
    }

    @discardableResult
    func refreshStudy(_ academic: AcademicStore, term: Term? = nil) async -> Bool {
        guard !academic.busy, !academic.isExample, academic.isSignedIn else { return false }
        let source: RefreshSource = term == nil ? .study : .term
        let id = begin(source)
        let updated = await academic.refresh(term: term)
        finish(id, source: source, results: academicResults(academic, updated: updated))
        return updated
    }

    func refreshGrades(_ academic: AcademicStore, source: RefreshSource) async {
        if source == .openGrades, academic.grades != nil { return }
        while academic.busy {
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
        }
        guard !Task.isCancelled, !academic.isExample, academic.isSignedIn else { return }
        // A concurrent campus sync may have populated the cache while we waited.
        if source == .openGrades, academic.grades != nil { return }
        let id = begin(source)
        await academic.loadGrades()
        finish(id, source: source, results: ["成绩": academic.lastGradeResult])
    }

    private func refreshNotices(_ academic: AcademicStore, _ client: AcademicClient) async -> String? {
        guard academic.isSignedIn else { return nil }
        do {
            let values = try await client.studentNotices(academic.studentCredentials())
            guard client === academic.student, !Task.isCancelled else { return "学工消息" }
            academic.inbox.receive(values)
            return nil
        } catch { return "学工消息" }
    }

    private func refreshPower(_ life: LifeStore, _ room: DormRoom?) async -> String? {
        guard let room else { return nil }
        return await life.loadPower(room) ? nil : "宿舍余电"
    }
}
