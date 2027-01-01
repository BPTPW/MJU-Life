import Foundation

nonisolated struct LaundryFloor: Decodable, Identifiable, Hashable {
    let name: String
    let machines: [String]
    var id: String { name }
    static let all = CampusServices.resource("LaundryFloors", as: [Self].self) ?? []
}

nonisolated struct LaundryStatus: Hashable, Sendable {
    let serial: String
    let name: String
    let address: String
    let online: Bool
    let state: Int
    let minutes: Int?
    let checkedAt: Date
    var kind: LaundryKind {
        name.contains("烘") || ["801793", "801794"].contains(serial) ? .dryer : .washer
    }

    var status: String {
        guard online else { return "离线" }
        switch state {
        case 1: return "空闲"
        case 2: return "运行中"
        case 3: return "离线"
        case 4: return "故障"
        case 5: return "已预约"
        default: return "状态未知"
        }
    }

    var estimatedEnd: Date? {
        guard state == 2, online, let minutes, (1 ... 480).contains(minutes) else { return nil }
        return checkedAt.addingTimeInterval(TimeInterval(minutes * 60))
    }
}

extension CampusServices {
    func laundry(serial: String, token: String) async throws -> LaundryStatus {
        let url = URL(string: "https://applet.cooleasy.net/Home/GetPriceList")!
        guard serial.captures(#"^([0-9]{5,8})$"#) != nil else {
            throw CampusError.malformed("请选择设备或填写 5 至 8 位设备编号。")
        }
        guard !token.isEmpty,
              token.utf8.allSatisfy({ (33 ... 126).contains($0) && $0 != 59 })
        else {
            throw CampusError.malformed("请填写本人有效的乐爽查询令牌。")
        }
        let endpoint = CampusHTTP.url(
            url,
            query: [("machineSn", serial), ("payName", "wxPay"), ("loginStatusId", token)]
        )
        var request = CampusHTTP.request(endpoint, ajax: true)
        request.httpShouldHandleCookies = false
        request.setValue("loginStatusId=\(token)", forHTTPHeaderField: "Cookie")
        let data = try await get(request)
        return try Self.decodeLaundry(data, serial: serial)
    }

    static func decodeLaundry(_ data: Data, serial: String) throws -> LaundryStatus {
        let root = try CampusHTTP.json(data)
        guard root.flag("success") == true || root.text("code") == "0" else {
            throw CampusError.malformed("查询未成功，请检查乐爽令牌是否过期。")
        }
        let row = (root["data"] as? JSONMap) ?? (root["Data"] as? JSONMap) ?? root
        let id = row.text("MachineSn", "machineSn")
        guard id.isEmpty || id == serial, let state = Int(row.text(
                  "MachineStatus",
                  "machineStatus"
              )),
              let online = row.flag("IsOnlineMachine") ?? row.flag("isOnlineMachine")
        else {
            throw CampusError.malformed("服务未返回所选设备的状态。")
        }
        return LaundryStatus(serial: serial, name: row.text("MachineTypeName", "machineTypeName"),
                             address: row.text("Address", "address"), online: online, state: state,
                             minutes: Int(row.text("RemainingTimeL", "remainingTimeL")),
                             checkedAt: Date())
    }
}
