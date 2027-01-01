import Foundation
import Security

/// Single-device, non-synchronizing keychain items. Neither account numbers nor tokens are lookup
/// keys.
actor KeychainStore {
    enum Item: String, Sendable { case identity, laundry, xiaoyi, water, emergency, parcels }

    static let shared = KeychainStore()
    private let service: String

    init(service: String = (Bundle.main.bundleIdentifier ?? "MJU-Life") + ".accounts") {
        self.service = service
    }

    private func query(_ item: Item) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: item.rawValue,
         kSecAttrSynchronizable as String: false]
    }

    func data(for item: Item) throws -> Data? {
        var lookup = query(item)
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess,
              let data = result as? Data else { throw CampusError.localStorage }
        return data
    }

    func save(_ data: Data, for item: Item) throws {
        let lookup = query(item)
        let values: [String: Any] = [
            kSecValueData as String: data,
            // Only the accounts used by app refresh need access after the first unlock.
            kSecAttrAccessible as String: item == .identity || item == .xiaoyi
                ? kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly :
                kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(lookup as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(lookup.merging(values) { _, new in new } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw CampusError.localStorage }
    }

    func remove(_ item: Item) throws {
        let status = SecItemDelete(query(item) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound
        else { throw CampusError.localStorage }
    }
}

nonisolated struct ProtectedFile<Value: Codable & Sendable>: Sendable {
    let url: URL

    init(
        name: String,
        directory: URL = URL.applicationSupportDirectory.appending(
            path: "Campus",
            directoryHint: .isDirectory
        )
    ) {
        url = directory.appending(path: name)
    }

    func read() throws -> Value? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(Value.self, from: Data(contentsOf: url))
    }

    func write(_ value: Value) throws {
        var directory = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        let data = try JSONEncoder().encode(value)
        try data.write(
            to: url,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func remove() throws {
        if FileManager.default
            .fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
    }
}
