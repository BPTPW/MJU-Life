import BackgroundTasks
import Observation
import UserNotifications

@Observable @MainActor
final class RefreshCoordinator {
    nonisolated static let identifier = "cn.bptpw.MJU-Life.refresh"
    private(set) var running = false
    private(set) var failure: String?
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
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
            }
        }
        guard !Task.isCancelled else { return }
        if Self.automatic { Self.schedule(academic.inbox, respectLastSuccess: true) }
        let first = !started
        started = true
        var entering = true
        while !Task.isCancelled {
            let now = Date.now
            let interval = Self.interval(fastUntil: academic.inbox.fastUntil, now: now)
            let due = now.timeIntervalSince(academic.inbox.lastSuccess ?? .distantPast) >= interval
            if Self.automatic
                && ((first && entering)
                    || (due && (entering || now.timeIntervalSince(attempted ?? .distantPast) >= 300)))
            {
                await refresh(academic, life)
            }
            entering = false
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    func refresh(_ academic: AcademicStore, _ life: LifeStore) async {
        guard !running, !life.ephemeral, !academic.isExample else { return }
        running = true
        defer { running = false }
        await academic.restore()
        guard !academic.isExample else { return }
        guard academic.restored else {
            failure = "无法读取本机账户"
            return
        }
        attempted = .now
        let user = academic.username
        let client = academic.student
        let room = life.power?.room
        async let timetable = refreshSchedule(academic)
        async let student = refreshNotices(academic, client)
        async let electricity = refreshPower(life, room)
        async let laundry: Void = life.refreshLaundry()
        let results = await [timetable, student, electricity].compactMap { $0 }
        guard user == academic.username, client === academic.student, !Task.isCancelled else { return }
        failure = results.isEmpty ? nil : results.joined(separator: "、") + "未更新，已保留本机数据。"
        if results.isEmpty { academic.inbox.refreshed(at: .now) }
        Self.schedule(academic.inbox)
        await laundry
    }

    private func refreshSchedule(_ academic: AcademicStore) async -> String? {
        guard academic.isSignedIn else { return nil }
        if academic.needsLogin { return "教务登录" }
        let scheduleUpdated = await academic.refresh()
        if academic.needsLogin { return "教务登录" }
        if academic.gradeError != nil { return scheduleUpdated ? "成绩" : "课表、考试与成绩" }
        return scheduleUpdated ? nil : "课表与考试"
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
