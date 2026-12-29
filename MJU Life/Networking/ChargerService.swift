import Foundation

nonisolated struct ChargerSnapshot: Codable, Sendable {
    nonisolated struct Device: Codable, Identifiable, Sendable {
        let logicalCode: String
        let groupName: String
        let online: Bool
        let ports: [Port]
        var id: String { logicalCode }
        var free: Int { online ? ports.filter(\.idle).count : 0 }
    }

    nonisolated struct Port: Codable, Identifiable, Sendable {
        let portNo: Int
        let portName: String?
        let status: String
        var id: Int { portNo }
        var idle: Bool { status.lowercased() == "idle" }
    }

    let ok: Bool
    let updatedAt: Double
    let devices: [Device]
    var date: Date { Date(timeIntervalSince1970: updatedAt / 1000) }
    var free: Int { devices.reduce(0) { $0 + $1.free } }
    var total: Int { devices.reduce(0) { $0 + $1.ports.count } }
    var areas: [String] { Set(devices.map(\.groupName)).sorted() }
}

extension CampusServices {
    func chargers() async throws -> ChargerSnapshot {
        let sources = [
            "https://raw.githubusercontent.com/Yun1uo-07/Mju-tool/charger-data/status.json",
            "https://cdn.jsdelivr.net/gh/Yun1uo-07/Mju-tool@charger-data/status.json"
        ]
        for source in sources {
            try Task.checkCancellation()
            var request = URLRequest(url: URL(string: source)!)
            request.timeoutInterval = 9
            guard let data = try? await get(request),
                  let result = try? JSONDecoder().decode(ChargerSnapshot.self, from: data),
                  result.ok, !result.devices.isEmpty, result.updatedAt > 0 else { continue }
            return result
        }
        throw CampusError.malformed("暂时取不到充电桩快照，请稍后重试。")
    }
}
