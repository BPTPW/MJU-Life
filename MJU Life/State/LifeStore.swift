import Foundation
import Observation
import UserNotifications

@MainActor @Observable
final class LifeStore {
    private nonisolated struct Archive: Codable, Sendable {
        var power: PowerReading?
        var runs: [LaundryRun] = []
        var selectedMachine = ""
    }

    weak var inbox: Inbox?
    private let services: CampusServices
    private let vault: KeychainStore
    private let file = ProtectedFile<Archive>(name: "life.json")
    private var archive = Archive()
    let ephemeral: Bool
    #if DEBUG
        private var simulatedRuns: [LaundryRun]?

        func beginTimeSimulation() {
            if simulatedRuns == nil { simulatedRuns = archive.runs }
        }

        func endTimeSimulation(now: Date) {
            simulatedRuns = nil
            removeExpired(now: now)
        }
    #endif

    private(set) var powerBusy = false
    private(set) var washerBusy = false
    private(set) var hasToken = false
    private(set) var status: LaundryStatus?
    var powerError: String?
    var washerError: String?
    var notice: String?

    var power: PowerReading? { archive.power }
    var runs: [LaundryRun] {
        #if DEBUG
            if let simulatedRuns { return simulatedRuns }
        #endif
        return archive.runs
    }

    var selectedMachine: String { archive.selectedMachine }

    init(
        services: CampusServices = CampusServices(),
        vault: KeychainStore = .shared,
        ephemeral: Bool = false
    ) {
        self.services = services
        self.vault = vault
        self.ephemeral = ephemeral
        if !ephemeral, let saved = try? file.read() {
            archive = saved
            removeExpired(now: .now)
        }
    }

    func binding(water: Bool) async throws -> AccountBinding? {
        guard !ephemeral,
              let data = try await vault.data(for: water ? .water : .xiaoyi) else { return nil }
        return try JSONDecoder().decode(AccountBinding.self, from: data)
    }

    func unbind(water: Bool) async throws {
        guard !ephemeral else { return }
        try await vault.remove(water ? .water : .xiaoyi)
        if !water { replaceLaundry([]) }
    }

    private func replaceLaundry(_ runs: [LaundryRun]) {
        let previous = archive.runs
        archive.runs.removeAll { $0.machine?.hasPrefix("xiaoyi:") == true }
        for var run in runs where !archive.runs.contains(where: { $0.machine == run.machine }) {
            if let old = previous.first(where: { $0.machine == run.machine }) { run.id = old.id }
            archive.runs.append(run)
        }
        persist()
    }

    func refreshLaundry() async -> Bool? {
        do {
            guard let binding = try await binding(water: false) else { return nil }
            _ = try await account(binding, water: false)
            return true
        } catch { return false }
    }

    func account(_ binding: AccountBinding, water: Bool,
                 new: Bool = false) async throws -> AccountSummary
    {
        guard !ephemeral else { throw CampusError.localStorage }
        if water {
            let summary = try await services.waterAccount(binding)
            if new { try await vault.save(JSONEncoder().encode(binding), for: .water) }
            return summary
        }
        let active = new ? binding : try await services.signIn(binding)
        try Task.checkCancellation()
        if !new,
           try await self.binding(water: false)?.secret != binding
               .secret { throw CancellationError() }
        if new {
            let summary = try await services.laundryAccount(active)
            try Task.checkCancellation()
            try await vault.save(JSONEncoder().encode(active), for: .xiaoyi)
            replaceLaundry(summary.running ?? [])
            return summary
        }
        try await vault.save(JSONEncoder().encode(active), for: .xiaoyi)
        let summary = try await services.laundryAccount(active)
        if let runs = summary.running,
           try await self.binding(water: false)?.secret == active.secret
        {
            replaceLaundry(runs)
        }
        return summary
    }

    func restoreToken() async {
        guard !ephemeral else { return }
        hasToken = (try? await vault.data(for: .laundry)) != nil
    }

    private func persist() {
        guard !ephemeral else { return }
        do { try file.write(archive) }
        catch { notice = "无法保存生活设置，请检查设备存储空间。" }
    }

    @discardableResult
    func loadPower(_ room: DormRoom) async -> Bool {
        guard !powerBusy else { return false }
        powerBusy = true
        powerError = nil
        defer { powerBusy = false }
        do {
            let reading = try await services.power(for: room)
            if !ephemeral && archive.power == nil {
                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                    .alert,
                    .sound,
                    .badge,
                ])
            }
            archive.power = reading
            inbox?.power(archive.power)
            persist()
            return true
        } catch {
            powerError = AcademicStore.explain(error)
            return false
        }
    }

    func forgetRoom() {
        inbox?.power(nil)
        archive.power = nil
        powerError = nil
        persist()
    }

    func loadWasher(serial: String, token: String) async {
        guard !washerBusy else { return }
        washerBusy = true
        washerError = nil
        status = nil
        defer { washerBusy = false }
        do {
            var secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if secret.isEmpty, let data = try await vault.data(for: .laundry) {
                secret = String(decoding: data, as: UTF8.self)
            }
            let value = try await services.laundry(serial: serial, token: secret)
            try Task.checkCancellation()
            if !token.isEmpty, !ephemeral { try await vault.save(Data(secret.utf8), for: .laundry) }
            hasToken = true
            status = value
            archive.selectedMachine = serial
            persist()
        } catch { washerError = AcademicStore.explain(error) }
    }

    func forgetToken() async {
        do {
            if !ephemeral { try await vault.remove(.laundry) }
            hasToken = false
            status = nil
            archive.selectedMachine = ""
            washerError = nil
            persist()
        } catch { washerError = AcademicStore.explain(error) }
    }

    @discardableResult
    func start(_ run: LaundryRun, now: Date = .now) -> Bool {
        guard run.interval.end > now, run.interval.duration > 0 else { return false }
        if let serial = run.machine,
           runs.contains(where: { $0.machine == serial && $0.interval.end > now })
        {
            washerError = "该设备已在计时，可到「活动」中查看。"
            return false
        }
        let ordered = (runs + [run]).sorted { $0.interval.end < $1.interval.end }
        #if DEBUG
            if simulatedRuns != nil {
                simulatedRuns = ordered
                return true
            }
        #endif
        archive.runs = ordered
        persist()
        return true
    }

    func stop(_ run: LaundryRun) {
        #if DEBUG
            if simulatedRuns != nil {
                simulatedRuns?.removeAll { $0.id == run.id }
                return
            }
        #endif
        archive.runs.removeAll { $0.id == run.id }
        if !ephemeral {
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [run.id.uuidString])
            center.removeDeliveredNotifications(withIdentifiers: [run.id.uuidString])
        }
        persist()
    }

    func removeExpired(now: Date) {
        #if DEBUG
            if simulatedRuns != nil { return }
        #endif
        if runs.contains(where: { $0.interval.end <= now }) {
            archive.runs.removeAll { $0.interval.end <= now }
            persist()
        }
    }

    func remind(_ run: LaundryRun) async {
        #if DEBUG
            if simulatedRuns != nil { return }
        #endif
        guard !ephemeral else { return }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound, .badge]) else {
                notice = "计时已开始。请在系统设置中允许通知，以便结束时提醒。"
                return
            }
            let remaining = run.interval.end.timeIntervalSinceNow
            guard remaining > 0, archive.runs.contains(run) else { return }
            let content = UNMutableNotificationContent()
            content.title = run.kind.rawValue + "计时结束"
            content.body = run.label.isEmpty ? "记得及时收取衣物。" : "\(run.label) · 记得及时收取衣物。"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, remaining),
                repeats: false
            )
            try await center.add(UNNotificationRequest(
                identifier: run.id.uuidString,
                content: content,
                trigger: trigger
            ))
        } catch { notice = "计时已开始，但未能设置结束提醒。" }
    }
}
