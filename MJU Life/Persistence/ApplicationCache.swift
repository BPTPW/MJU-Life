import Foundation
import Observation

/// Keep list snapshots separate from the schedule so a concurrent sync never rolls one back.
@MainActor @Observable
final class ApplicationCache {
    private nonisolated struct Snapshot: Codable {
        let owner: String
        var lists: [String: [StudentApplication]] = [:]
    }

    private let file: ProtectedFile<Snapshot>
    private var snapshot: Snapshot?
    private(set) var saveFailed = false

    init(directory: URL? = nil) {
        file = directory.map { ProtectedFile(name: "applications.json", directory: $0) }
            ?? ProtectedFile(name: "applications.json")
    }

    func restore(owner: String?) {
        saveFailed = false
        guard let owner else {
            snapshot = nil
            try? file.remove()
            return
        }
        if let stored = try? file.read(), stored.owner == owner {
            snapshot = stored
        } else {
            snapshot = Snapshot(owner: owner)
            try? file.remove()
        }
    }

    var hasActiveApplications: Bool {
        snapshot?.lists.values.contains { $0.contains(where: \.active) } ?? false
    }

    func list(_ service: StudentService, owner: String?) -> [StudentApplication]? {
        guard let owner, snapshot?.owner == owner else { return nil }
        return snapshot?.lists[service.rawValue]
    }

    func replace(_ rows: [StudentApplication], for service: StudentService, owner: String) {
        guard var next = snapshot, next.owner == owner else { return }
        next.lists[service.rawValue] = rows
        snapshot = next
        do {
            try file.write(next)
            saveFailed = false
        } catch { saveFailed = true }
    }
}
