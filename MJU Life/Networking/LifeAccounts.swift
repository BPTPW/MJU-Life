import CryptoKit
import Foundation

nonisolated struct AccountBinding: Codable, Sendable {
    let phone: String
    var secret: String
    var area = ""
}

nonisolated struct AccountSummary: Sendable {
    var fields: [String]
    var history: [String] = []
    var running: [LaundryRun]?
}

extension CampusServices {
    private static let washerAPI = URL(string: "https://qtx2015.com/api/")!

    func challenge(_ uuid: String) async throws -> Data {
        let url = CampusHTTP.url(
            Self.washerAPI.appending(path: "ImageServlet/getImg"), query: [("uuid", uuid)]
        )
        var request = CampusHTTP.request(url, body: [])
        request.setValue("okhttp/4.9.1", forHTTPHeaderField: "User-Agent")
        do { return try await get(request) } catch CampusError.unavailable(405) {
            return try await get(CampusHTTP.request(url))
        }
    }

    private func washer(
        _ path: String,
        _ account: AccountBinding,
        _ fields: [(String, String)]
    ) async throws
        -> JSONMap
    {
        var request = CampusHTTP.request(
            Self.washerAPI.appending(path: path),
            body: fields,
            ajax: true
        )
        for (key, value) in [
            "phone": account.phone, "token": account.secret, "phoneModel": "iPhone",
            "User-Agent": "okhttp/4.9.1",
        ] {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let root = try CampusHTTP.json(await get(request))
        if root.text("success") == "601",
           path.contains("getOperList") { return ["rsObj": [JSONMap]()] }
        guard ["0", "1"].contains(root.text("success")) else {
            throw CampusError
                .malformed(root.text("msg").isEmpty ? "小依请求失败，请重新登录。" : root.text("msg"))
        }
        return root
    }

    func sendCode(phone: String, uuid: String, captcha: String) async throws {
        _ = try await washer(
            "validCode/getValidCode", .init(phone: phone, secret: ""),
            [("phone", phone), ("uuid", uuid), ("validCode", captcha)]
        )
    }

    func signIn(
        _ account: AccountBinding, uuid: String = "", captcha: String = "", password: String = "",
        sms: String = ""
    ) async throws -> AccountBinding {
        var fields = [("loginType", "1")]
        var action = "autoLogin"
        if account.secret.isEmpty {
            action = sms.isEmpty ? "pwdLogin" : "codeLogin"
            fields = [
                ("phone", account.phone), ("uuid", uuid),
                ("validCode", sms.isEmpty ? captcha : sms),
                ("phoneModel", "iPhone"),
                ("phoneSystemVersion", ProcessInfo.processInfo.operatingSystemVersionString),
            ]
            if sms.isEmpty {
                let digest = Insecure.MD5.hash(data: Data(password.utf8))
                    .map { String(
                        format: "%02x",
                        $0
                    ) }
                    .joined()
                fields.append(("password", digest))
            } else {
                fields.append(("areaCode", ""))
            }
        }
        let result = try await washer("account/" + action, account, fields)
        guard let row = result["rsObj"] as? JSONMap else { throw CampusError.expired }
        let token = row.text("token", "accessToken")
        let area = row.text("areaCode")
        guard !token.isEmpty || !account.secret.isEmpty else { throw CampusError.expired }
        return AccountBinding(
            phone: account.phone, secret: token.isEmpty ? account.secret : token,
            area: area.isEmpty ? account.area : area
        )
    }

    private func money(_ raw: String) -> String {
        guard let value = Double(raw), value.isFinite else { return "—" }
        return String(format: "%.2f", value)
    }

    func laundryAccount(_ account: AccountBinding) async throws -> AccountSummary {
        let result = try await washer("userInfo/getUserInfo", account, [("areaCode", account.area)])
        guard let row = result["rsObj"] as? JSONMap else { throw CampusError.expired }
        var summary = AccountSummary(fields: [
            row.text("nickname"), row.text("areaName"),
            "余额　¥" + money(row.text("remainMoney")), "次卡　" + row.text("cardCounts"),
            "月卡　" + row.text("monthCount"),
        ])
        let history = try? await washer(
            "operInfo/getOperList2", account, [("pageNum", "1"), ("pageSize", "15")]
        )
        guard let rows = history?["rsObj"] as? [JSONMap] else {
            summary.history = ["暂时无法获取洗衣记录"]
            return summary
        }
        summary.running = []
        var incomplete = false
        for item in rows {
            let name = item.text("deviceName")
            let status = item.text("defineUseStatusDetail")
            let info = [
                name, item.text("washDetail", "defineUseType"), status,
                item.text("begTime", "payTime"),
            ]
            summary.history.append(info.filter { !$0.isEmpty }.joined(separator: " · "))
            guard !name.isEmpty, status.contains("进行") || status.contains("洗衣中") else { continue }
            let result = try? await washer("device/getDevice", account, [("deviceName", name)])
            guard let device = result?["rsObj"] as? JSONMap,
                  Int(device.text("status")) == 2, let minutes = Int(device.text("leftMinutes")),
                  minutes > 0
            else {
                incomplete = true
                continue
            }
            let now = Date.now
            let label = ["小依", name, item.text("washDetail")]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            summary.running?.append(
                LaundryRun(
                    kind: .washer, label: label,
                    interval: DateInterval(start: now, duration: Double(minutes) * 60),
                    machine: "xiaoyi:" + name
                )
            )
        }
        if incomplete && summary.running?.isEmpty == true { summary.running = nil }
        return summary
    }

    func waterAccount(_ account: AccountBinding) async throws -> AccountSummary {
        func rows(_ path: String, size: Int) async throws -> [JSONMap] {
            let base = URL(string: "http://water.admin.yadujingshui.com/water/")!
            let url = CampusHTTP.url(
                base.appending(path: path),
                query: [("uid", account.secret), ("page", "1"), ("page_size", String(size))]
            )
            let reply = try await transport.send(CampusHTTP.request(url))
            guard CampusHTTP.sameOrigin(base, reply.url), reply.status == 200,
                  let records = try CampusHTTP.json(reply.body)["data"] as? [JSONMap]
            else { throw CampusError.malformed("无法读取直饮水账户。") }
            return records
        }
        let matches: (JSONMap) -> Bool = {
            $0.text("uid") == account.secret && $0.text("mobile") == account.phone
        }
        var member = try await rows("rechargeApi/getRecharges", size: 1).first(where: matches)
        if member ==
            nil { member = try await rows("withdrawApi/getLogs", size: 1).first(where: matches) }
        guard let member else { throw CampusError.malformed("无法从充值或退款记录核对手机号与 UID，请检查后重试。") }
        let logs = try await rows("xcxApi/walletLogs", size: 15)
        var fields = [member.text("school"), "UID　" + account.secret]
        if let latest = logs.first, !latest.text("balance").isEmpty {
            fields.append("最近流水余额　¥" + money(latest.text("balance")))
        }
        return AccountSummary(
            fields: fields,
            history: logs.map {
                [
                    $0.text("type", "title"), $0.text("sign") + "¥" + money($0.text("money")),
                    $0.text("add_time"),
                ].joined(separator: " · ")
            }
        )
    }
}
