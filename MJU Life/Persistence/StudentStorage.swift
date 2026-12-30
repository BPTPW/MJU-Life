import Foundation

nonisolated struct StudentArchive: Codable, Sendable {
    var result: SyncResult
    var startDates: [String: Date] = [:]

    mutating func store(_ value: SyncResult) {
        startDates[result.schedule.term.id] = result.schedule.term.start
        startDates[value.schedule.term.id] = value.schedule.term.start
        let previousColors = result.schedule.courseColors
        result = value
        result.schedule.assignCourseColors(previous: previousColors ?? [:])
    }
}

actor StudentStorage {
    private struct Identity: Codable {
        let id: UUID
        let credentials: Credentials
    }

    private struct Cached: Codable {
        let identity: UUID
        let archive: StudentArchive
    }

    private let vault: KeychainStore
    private let file: ProtectedFile<Cached>

    init(vault: KeychainStore = .shared, directory: URL? = nil) {
        self.vault = vault
        file = directory.map { ProtectedFile(name: "schedule.json", directory: $0) }
            ?? ProtectedFile(name: "schedule.json")
    }

    private func identity() async throws -> Identity? {
        guard let data = try await vault.data(for: .identity) else { return nil }
        return try JSONDecoder().decode(Identity.self, from: data)
    }

    func restore() async throws -> (String, StudentArchive?)? {
        guard let identity = try await identity() else { return nil }
        // Upgrade older on-device items so scheduled refresh can run with the screen locked.
        if UserDefaults.standard.bool(forKey: "campusStorageUpgraded") == false {
            try await vault.save(JSONEncoder().encode(identity), for: .identity)
            UserDefaults.standard.set(true, forKey: "campusStorageUpgraded")
        }
        let cache = try? file.read()
        let archive = cache?.identity == identity.id ? cache?.archive : nil
        return (identity.credentials.username, archive)
    }

    func credentials() async throws -> Credentials {
        guard let credentials = try await identity()?.credentials else { throw CampusError.expired }
        return credentials
    }

    func save(_ archive: StudentArchive, newLogin: Credentials?) async throws {
        let id: UUID
        if let newLogin {
            let previous = try await identity()
            id = previous?.credentials.username == newLogin.username ? previous!.id : UUID()
            try await vault.save(
                JSONEncoder().encode(Identity(id: id, credentials: newLogin)),
                for: .identity
            )
        } else {
            guard let stored = try await identity() else { throw CampusError.expired }
            id = stored.id
        }
        try file.write(Cached(identity: id, archive: archive))
    }

    func clear() async throws {
        try await vault.remove(.identity)
        try file.remove()
    }
}
