import CryptoKit
import Foundation

/// 每次登录或查询使用独立的临时会话，不与教务和其他平台共享 Cookie。
final class ParcelClient {
    private let session = PrivateSession()

    func request(_ endpoint: String, query: [(String, String)] = [],
                 headers: [String: String] = [:], body: JSONMap? = nil,
                 post: Bool = false) async throws -> JSONMap
    {
        guard let base = URL(string: endpoint),
              base.scheme == "https" else { throw ParcelFailure.invalid }
        let url = query.isEmpty ? base : CampusHTTP.url(base, query: query)
        var request = CampusHTTP.request(url, ajax: true)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        if post || body != nil { request.httpMethod = "POST" }
        if post, body == nil { request.setValue(
            "application/x-www-form-urlencoded",
            forHTTPHeaderField: "Content-Type"
        ) }
        if let body {
            request.setValue("application/json;charset=UTF-8", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let response = try await session.send(request)
        switch response.status {
        case 401, 403, 302: throw ParcelFailure.expired
        case 429: throw ParcelFailure.limited
        case 200 ..< 300: break
        default: throw ParcelFailure.network
        }
        guard var json = try? CampusHTTP.json(response.body) else { throw ParcelFailure.invalid }
        if let jwt = response.jwt { json["jwt-token"] = jwt }
        return json
    }

    func cookies(at endpoint: String) -> [String: String] {
        var result: [String: String] = [:]
        for cookie in session
            .cookies(for: URL(string: endpoint)!)
        {
            result[cookie.name] = cookie.value
        }
        return result
    }

    func md5(_ input: String) -> String {
        Insecure.MD5.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    var milliseconds: String { String(Int64(Date.now.timeIntervalSince1970 * 1000)) }
}

extension ParcelClient {
    func cainiaoList(_ token: String) async throws -> [Parcel] {
        var result: [Parcel] = []
        var previous: [String] = []
        var page = 1
        while true {
            let data = try await mtop("search.queryMultiStationPackages", token,
                                      data: #"{"stationType":"XY","pageNo":\#(page),"pageSize":10}"#)
            let batch = ParcelDecoder.cainiaoPage(data)
            let keys = batch.parcels.map { $0.tracking + "|" + $0.code }
            if !keys.isEmpty && keys == previous && keys
                .allSatisfy({ !$0.hasPrefix("|") }) { break }
            result += batch.parcels
            if batch.count == 0 || data.flag("hasMore") == false ||
                (batch.count < 10 && data.flag("hasMore") != true) { break }
            guard page < 50 else { throw ParcelFailure.invalid }
            previous = keys
            page += 1
        }
        return result
    }

    func cainiaoIdentity(_ token: String) async throws -> ParcelIdentity {
        let data = try await mtop("identity.getIdentityMessage", token, data: "{}")
        return try ParcelIdentity(.qr, data.text("identityCode"))
    }

    private func mtop(_ method: String, _ token: String, data: String) async throws -> JSONMap {
        let api = "mtop.cainiao.pickup." + method
        let endpoint = "https://h5api.m.taobao.com/h5/\(api.lowercased())/1.0/"
        let appKey = "12574478"
        // 将登录 Cookie 放进同一个临时会话。网关更新签名令牌时，URLSession 仍会附带登录态。
        if cookies(at: endpoint)["cookie2"] == nil {
            for pair in token.components(separatedBy: "; ") {
                let parts = pair.split(separator: "=", maxSplits: 1)
                guard parts.count == 2, let cookie = HTTPCookie(properties: [
                    .domain: ".taobao.com", .path: "/", .secure: "TRUE",
                    .name: String(parts[0]), .value: String(parts[1]),
                ]) else { continue }
                session.store(cookie)
            }
        }
        for attempt in 0 ... 1 {
            let key = cookies(at: endpoint)["_m_h5_tk"]?.prefix { $0 != "_" } ?? ""
            let time = milliseconds
            let sign = md5("\(key)&\(time)&\(appKey)&\(data)")
            let json = try await request(endpoint, query: [
                ("jsv", "2.6.1"), ("appKey", appKey), ("t", time), ("sign", sign),
                ("api", api), ("v", "1.0"), ("needLogin", "true"), ("type", "originaljson"),
                ("dataType", "json"), ("data", data),
            ], headers: ["Referer": "https://pages-fast.m.taobao.com/"])
            let status = (json["ret"] as? [String])?.first ?? ""
            if status.hasPrefix("SUCCESS"), let payload = json.object("data")["data"] as? JSONMap {
                return payload
            }
            if status.contains("TOKEN_"), attempt == 0 { continue }
            if status.contains("SESSION_EXPIRED") || status
                .contains("TOKEN_") { throw ParcelFailure.expired }
            if status.contains("LIMIT") { throw ParcelFailure.limited }
            if status.contains("waybill-5026") || status
                .contains("手淘用户不存在") { throw ParcelFailure.activation }
            throw ParcelFailure.invalid
        }
        throw ParcelFailure.expired
    }
}

extension ParcelClient {
    private var sfBase: String { "https://mcs-mimp-web.sf-express.com" }

    private func sf(_ method: String, body: JSONMap = [:],
                    token: String? = nil) async throws -> JSONMap
    {
        let time = milliseconds
        let system = "MCS-MIMP-CORE"
        let signature = md5("token=wwesldfs29aniversaryvdld29&timestamp=\(time)&sysCode=\(system)")
        var headers = [
            "timestamp": time, "signature": signature, "sysCode": system,
            "channel": "weixin", "platform": "OTHER", "Origin": sfBase,
            "Referer": sfBase +
                (token == nil ? "/login" : "/origin/a/mimp-member-right/campusZoneId"),
        ]
        headers["Cookie"] = token
        let path = token == nil ? method : "commonPost/~memberManage~studentService~" + method
        let json = try await request(sfBase + "/mcs-mimp/" + path, headers: headers, body: body)
        guard ["", "0", "null"].contains(json.text("errorCode")), json.flag("success") != false
        else { throw token == nil ? ParcelFailure.verification : ParcelFailure.expired }
        return json
    }

    func sfSend(phone: String, validation: [String: String]) async throws {
        _ = try await sf("sendValidCode", body: ["sendMobile": phone, "captcha_args": validation])
    }

    func sfLogin(phone: String, sms: String) async throws -> ParcelAccount {
        _ = try await sf("loginByMobile", body: [
            "channel": "WEIXIN", "mobile": phone, "validCode": sms, "from": "weixin",
        ])
        let jar = cookies(at: sfBase + "/mcs-mimp/commonPost/")
        guard ["sessionId", "JSESSIONID", "_login_user_id_"]
            .contains(where: { jar[$0]?.isEmpty == false })
        else { throw ParcelFailure.verification }
        return ParcelAccount(platform: .sf, number: phone,
                             token: jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
    }

    func sfList(_ token: String) async throws -> [Parcel] {
        let data = try await sf("queryStudentWaittingWaybill", token: token)
        guard data.flag("success") == true else { throw ParcelFailure.invalid }
        return ParcelDecoder.sf(data.rows("obj"))
    }

    func sfIdentity(_ token: String) async throws -> ParcelIdentity {
        let data = try await sf("createIdentityCode", token: token)
        return try ParcelIdentity(.barcode, data.text("obj"))
    }
}
