import BackgroundTasks
import Observation
import OSLog
import UserNotifications

nonisolated enum RefreshWork: String, CaseIterable {
    case academic, student, applications, power, laundry

    func dueDate(lastAttempt: Date?, hasActiveApplications: Bool) -> Date {
        let interval: TimeInterval = (self == .student || self == .applications) &&
            hasActiveApplications
            ? 20 * 60 : 60 * 60
        return lastAttempt?.addingTimeInterval(interval) ?? .distantPast
    }

    func runsAutomatically(signedIn: Bool, boundPower: Bool, background: Bool) -> Bool {
        switch self {
        case .academic, .student: signedIn
        case .applications: signedIn && !background
        case .power: boundPower
        case .laundry: !background
        }
    }
}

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
    private static let logger = Logger(
        subsystem: "cn.bptpw.MJU-Life",
        category: "BackgroundRefresh"
    )

    static var automatic: Bool {
        UserDefaults.standard.object(forKey: "automaticRefresh") as? Bool ?? true
    }

    private func nextDate(_ work: RefreshWork, _ academic: AcademicStore) -> Date {
        work.dueDate(lastAttempt: academic.inbox.lastAttempt(work),
                     hasActiveApplications: academic.applications.hasActiveApplications)
    }

    private func availableWork(_ academic: AcademicStore, _ life: LifeStore,
                               background: Bool) -> [RefreshWork]
    {
        RefreshWork.allCases.filter {
            $0.runsAutomatically(
                signedIn: academic.isSignedIn,
                boundPower: life.power != nil,
                background: background
            )
        }
    }

    func schedule(_ academic: AcademicStore, _ life: LifeStore) async {
        guard !life.ephemeral, !academic.isExample else { return }
        let scheduler = BGTaskScheduler.shared
        let pending = await scheduler.pendingTaskRequests()
            .first { $0.identifier == Self.identifier }
        guard !Task.isCancelled else { return }
        guard Self.automatic else {
            scheduler.cancel(taskRequestWithIdentifier: Self.identifier)
            return
        }
        let now = Date.now
        let next = academic.restored
            ? availableWork(academic, life, background: true).map { nextDate($0, academic) }.min()
            : now.addingTimeInterval(5 * 60)
        guard let next else {
            scheduler.cancel(taskRequestWithIdentifier: Self.identifier)
            return
        }
        let earliest = max(next, now.addingTimeInterval(60))
        if let existing = pending?.earliestBeginDate,
           abs(existing.timeIntervalSince(earliest)) < 2 || (next <= now && existing <= earliest)
        {
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: Self.identifier)
        request.earliestBeginDate = earliest
        do {
            try scheduler.submit(request)
            Self.logger.info("Submitted app refresh for \(earliest, privacy: .public)")
        } catch {
            let code = (error as NSError).code
            Self.logger.error("App refresh submission failed with code \(code, privacy: .public)")
        }
    }

    func foreground(_ academic: AcademicStore, _ life: LifeStore) async {
        await academic.restore()
        await life.restoreToken()
        guard !Task.isCancelled, !life.ephemeral, !academic.isExample,
              academic.restored else { return }
        if academic.isSignedIn || life.power != nil {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
        }
        guard !Task.isCancelled else { return }
        academic.inbox.updateBadge()
        await schedule(academic, life)
        let first = !started
        started = true
        var entering = true
        while !Task.isCancelled {
            if Self.automatic {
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
        _ id: UUID, source: RefreshSource, results: [String: RefreshOutcome],
        cancelled: Bool = false
    ) {
        let stopped = cancelled || Task.isCancelled
        let success = results.values.contains(.success)
        let failed = results.values.contains(where: \.isFailure)
        #if DEBUG
            let status = stopped ? "已取消" : failed ? (success ? "部分失败" : "失败") : success ? "成功" :
                "已跳过"
            history.finish(id, status: status, results: results)
        #endif
        guard source.manual, !stopped else { return }
        if failed { manualFailure += 1 } else if success { manualSuccess += 1 }
    }

    func refresh(_ academic: AcademicStore, _ life: LifeStore, source: RefreshSource) async {
        guard !life.ephemeral, !academic.isExample, !Task.isCancelled,
              source.manual || Self.automatic else { return }
        guard !running else {
            if source == .background { await schedule(academic, life) }
            return
        }
        running = true
        defer { running = false }
        await academic.restore()
        guard !academic.isExample, !Task.isCancelled,
              source.manual || Self.automatic else { return }
        guard academic.restored else {
            failure = "无法读取本机账户"
            let id = begin(source)
            finish(id, source: source, results: ["读取本机账户": .failed])
            await schedule(academic, life)
            return
        }
        let now = Date.now
        let work = Set(source.manual ? RefreshWork.allCases :
            availableWork(academic, life, background: source == .background).filter {
                ($0 != .academic || !academic.busy) && nextDate($0, academic) <= now
            })
        guard !work.isEmpty else {
            if source == .background { await schedule(academic, life) }
            return
        }

        let id = begin(source)
        if !source.manual { academic.inbox.recordAttempt(work, at: now) }
        if source == .background {
            // Keep a request pending if iOS expires this execution before it reaches the network
            // results.
            await schedule(academic, life)
        }
        let user = academic.username
        let client = academic.student
        let room = life.power?.room
        async let timetable = work.contains(.academic) ? refreshSchedule(academic) : [:]
        async let student = refreshStudent(
            academic,
            client,
            work: work.intersection([.student, .applications])
        )
        async let electricity = work.contains(.power) ? refreshPower(life, room) : [:]
        async let laundry = work.contains(.laundry) ? refreshLaundry(life) : [:]
        var outcomes = await [
            RefreshWork.academic: timetable, .power: electricity, .laundry: laundry,
        ]
        for (item, results) in await student {
            outcomes[item] = results
        }
        guard user == academic.username, client === academic.student, !Task.isCancelled else {
            finish(id, source: source, results: [:], cancelled: true)
            return
        }
        var details: [String: RefreshOutcome] = [:]
        var completed: Set<RefreshWork> = []
        for item in work {
            let results = outcomes[item, default: [:]]
            details.merge(results) { _, latest in latest }
            if results.values.allSatisfy({ $0 == .success }), !results.isEmpty {
                completed.insert(item)
            }
        }
        if source.manual { academic.inbox.recordAttempt(completed, at: .now) }
        let failed = details.filter { $0.value.isFailure }.keys.sorted()
        failure = failed.isEmpty ? nil : failed.joined(separator: "、") + "未更新，已保留本机数据。"
        finish(id, source: source, results: details)
        await schedule(academic, life)
    }

    private func refreshSchedule(_ academic: AcademicStore) async -> [String: RefreshOutcome] {
        guard academic.isSignedIn else { return ["课表与考试": .signedOut, "成绩": .signedOut] }
        guard !academic.needsLogin else { return ["教务登录": .loginRequired] }
        guard !academic.busy else { return ["课表与考试": .skipped, "成绩": .skipped] }
        let updated = await academic.refresh()
        return academicResults(academic, updated: updated)
    }

    private func academicResults(_ academic: AcademicStore,
                                 updated: Bool) -> [String: RefreshOutcome]
    {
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

    private func refreshStudent(
        _ academic: AcademicStore, _ client: AcademicClient, work: Set<RefreshWork>
    ) async -> [RefreshWork: [String: RefreshOutcome]] {
        guard !work.isEmpty else { return [:] }
        func results(_ outcome: RefreshOutcome) -> [RefreshWork: [String: RefreshOutcome]] {
            Dictionary(uniqueKeysWithValues: work.map { item in
                (item, [item == .student ? "学工消息" : "申请状态": outcome])
            })
        }
        guard let owner = academic.username else { return results(.signedOut) }
        let credentials: Credentials
        do { credentials = try await academic.studentCredentials() }
        catch { return results(.failed) }
        var outcomes = results(.success)
        if work.contains(.student) {
            do {
                let notices = try await client.studentNotices(credentials)
                guard client === academic.student, !Task.isCancelled else { return [:] }
                academic.inbox.receive(notices)
            } catch { outcomes[.student] = ["学工消息": .failed] }
        }

        guard work.contains(.applications) else { return outcomes }
        for service in [StudentService.leave, .vacation] {
            guard client === academic.student, !Task.isCancelled else { return [:] }
            let previous = academic.applications.list(service, owner: owner)
            do {
                let rows = try await client.applicationUpdates(
                    credentials,
                    service: service,
                    previous: previous
                )
                guard client === academic.student, !Task.isCancelled else { return [:] }
                if academic.applications.list(service, owner: owner) == previous {
                    academic.applications.replace(rows, for: service, owner: owner)
                }
            } catch { outcomes[.applications] = ["申请状态": .failed] }
        }
        return outcomes
    }

    private func refreshPower(_ life: LifeStore,
                              _ room: DormRoom?) async -> [String: RefreshOutcome]
    {
        guard let room else { return ["宿舍余电": .unbound] }
        return ["宿舍余电": await life.loadPower(room) ? .success : .failed]
    }

    private func refreshLaundry(_ life: LifeStore) async -> [String: RefreshOutcome] {
        let result = await life.refreshLaundry()
        return ["小依洗衣": result.map { $0 ? .success : .failed } ?? .unbound]
    }
}
