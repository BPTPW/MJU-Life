import Foundation

nonisolated struct DirectoryEntry: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let subMenus: [DirectoryEntry]?
    var children: [DirectoryEntry] { subMenus ?? [] }
}

nonisolated struct DormRoom: Codable, Hashable {
    let areaID: String
    let buildingID: String
    let roomID: String
    let name: String

    init(area: DirectoryEntry, building: DirectoryEntry, room: DirectoryEntry) {
        areaID = area.id
        buildingID = building.id
        roomID = room.id
        name = "\(building.name) · \(room.name)"
    }
}

nonisolated struct DormDirectory: Decodable {
    let areas: [DirectoryEntry]
    static let shared = CampusServices.resource("Rooms", as: Self.self) ?? Self(areas: [])
}

nonisolated struct DailyElectricity: Codable, Identifiable, Hashable {
    let date: String
    let usage: Double
    var id: String { date }
}

nonisolated struct PowerReading: Codable, Hashable {
    let room: DormRoom
    let remaining: Double
    let history: [DailyElectricity]
    let historyAvailable: Bool
    let date: Date
}

nonisolated struct CampusServices: Sendable {
    var transport: any HTTPTransport = PrivateSession()

    static func resource<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    func get(_ request: URLRequest) async throws -> Data {
        guard let url = request.url, url.scheme == "https" else { throw CampusError.unsafeAddress }
        let response = try await transport.send(request)
        guard CampusHTTP.sameOrigin(response.url, url) else { throw CampusError.unsafeAddress }
        guard (200 ... 299).contains(response.status)
        else { throw CampusError.unavailable(response.status) }
        return response.body
    }

    static func powerRequest(_ room: DormRoom, history: Bool) -> URLRequest {
        let endpoint = URL(string: "https://www.weihouqin.cn/agent/app/index.php")!
        let url = CampusHTTP.url(endpoint, query: [
            ("i", "191"), ("c", "entry"), ("op", history ? "getelecday" : "getelec"),
            ("do", "rechargeelec"), ("m", "maihu_yktservice"),
        ])
        return CampusHTTP.request(
            url,
            body: [room.areaID, room.buildingID, room.roomID].map { ("room_id[]", $0) },
            ajax: true
        )
    }

    func power(for room: DormRoom) async throws -> PowerReading {
        let data = try await get(Self.powerRequest(room, history: false))
        let remaining = try Self.balance(data)
        let history = try? Self.history(await get(Self.powerRequest(room, history: true)))
        try Task.checkCancellation()
        return PowerReading(room: room, remaining: remaining, history: history ?? [],
                            historyAvailable: history != nil, date: .now)
    }

    static func balance(_ data: Data) throws -> Double {
        let result = try CampusHTTP.json(data)
        guard (result.flag("sucess") ?? result.flag("success")) == true,
              let raw = result.text("elec").captures(#"(-?\d+(?:\.\d+)?)"#)?.first,
              let value = Double(raw), value.isFinite
        else {
            throw CampusError.malformed("未查到该电表的余量，请核对楼栋和房间。")
        }
        return value
    }

    static func history(_ data: Data) throws -> [DailyElectricity] {
        let result = try CampusHTTP.json(data)
        guard result.text("code") == "0", let list = result["list"] as? [JSONMap] else {
            throw CampusError.malformed("暂时无法获取用电记录。")
        }
        let records: [DailyElectricity] = list.compactMap {
            let day = $0.text("elecdate")
            guard !day.isEmpty, let usage = Double($0.text("useelec")),
                  usage.isFinite else { return nil }
            return DailyElectricity(date: day, usage: usage)
        }
        return Array(AcademicDecoder.unique(records).sorted { $0.date < $1.date }.suffix(30))
    }
}
