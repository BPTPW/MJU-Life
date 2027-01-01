import Foundation
import WebKit

/// 多多驿站的请求头由随包的网页模块生成。隔离站点数据，脚本不接触手机号、验证码或会话。
@MainActor
final class DuoduoClient {
    private let http = ParcelClient()
    private var engine: WKWebView?
    private var serverOffset: TimeInterval?

    func requestHeader(time: String) async throws -> String {
        let view: WKWebView
        if let engine {
            view = engine
        } else {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            view = WKWebView(frame: .zero, configuration: configuration)
            let html = """
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-eval'">
            <body></body>
            """
            view.loadHTMLString(
                html,
                baseURL: URL(string: "https://mdkd.pinduoduo.com/weixin/package")
            )
            for _ in 0 ..< 100 where view.isLoading {
                try await Task.sleep(for: .milliseconds(50))
            }
            guard !view.isLoading else { throw ParcelFailure.invalid }
            engine = view
        }
        func module(_ name: String) throws -> String {
            guard let url = Bundle.main.url(forResource: "PDD_" + name, withExtension: "txt")
            else { throw ParcelFailure.invalid }
            return try String(contentsOf: url, encoding: .utf8)
        }
        let script = try """
        const shim = {exports:{}}, client = {exports:{}};
        (function(e,t){ \(module("8oxB")) })(shim.exports, shim);
        (\(module("fbeZ").dropFirst(5)))(client, client.exports, () => shim.exports);
        const sdk = new client.exports({serverTime:time});
        return await Promise.race([sdk.messagePackSync(), new Promise(resolve => setTimeout(()=>resolve(null),8000))]);
        """
        let value = try await view.callAsyncJavaScript(
            script,
            arguments: ["time": time],
            in: nil,
            contentWorld: .page
        )
        guard let value = value as? String, !value.isEmpty else { throw ParcelFailure.invalid }
        return value
    }

    private func call(_ path: String, token: String? = nil, body: JSONMap) async throws -> JSONMap {
        if serverOffset == nil {
            let clock = try? await http.request("https://api.pinduoduo.com/api/server/_stm")
            serverOffset = Double(clock?.text("server_time") ?? "").map {
                $0 / 1000 - Date.now.timeIntervalSince1970
            } ?? 0
        }
        try Task.checkCancellation()
        let now = Date.now.timeIntervalSince1970 + (serverOffset ?? 0)
        let header = try await requestHeader(time: String(Int64(now * 1000)))
        var headers = ["anti-content": header]
        var data = body
        if let token {
            headers["accesstoken"] = token
        } else {
            headers["Referer"] = "https://mobile.yangkeduo.com/login.html"
            data["anti_content"] = header
        }
        let json = try await http.request("https://mobile.yangkeduo.com/proxy/api/api/" + path,
                                          query: token == nil ? [("pdduid", "0")] : [],
                                          headers: headers, body: data)
        switch json.text("error_code") {
        case "40001": throw ParcelFailure.expired
        case "54001": throw ParcelFailure.limited
        case "", "0": break
        default: throw token == nil ? ParcelFailure.verification : ParcelFailure.invalid
        }
        if token == nil { return json }
        guard let result = json["result"] as? JSONMap else { throw ParcelFailure.invalid }
        return result
    }

    func login(phone: String, sms: String? = nil) async throws -> ParcelAccount? {
        var body: JSONMap = ["mobile": phone, "add_cookie": true, "support_enhance_type": 6,
                             "login_app_id": 155, "country_id": 1, "tel_code": 86]
        body["code"] = sms
        let json = try await call(
            sms == nil ? "sigerus/mobile/code/request" : "sigerus/login_mobile",
            body: body
        )
        guard json.flag("success") != false else { throw ParcelFailure.verification }
        guard sms != nil else { return nil }
        let token = json.text("access_token")
        guard !token.isEmpty else { throw ParcelFailure.verification }
        return ParcelAccount(platform: .duoduo, number: phone, token: token)
    }

    func list(_ token: String) async throws -> [Parcel] {
        var rows: [Parcel] = []
        var failure: Error?
        do {
            let station = try await call(
                "express_trackbox/station/package",
                token: token,
                body: ["entry_source": "WX"]
            )
            rows += ParcelDecoder.duoduo(station)
        } catch { failure = error }
        try await Task.sleep(for: .milliseconds(800))
        do {
            for page in 0 ..< 5 {
                if page > 0 { try await Task.sleep(for: .seconds(2)) }
                let data = try await call("express_trackbox/list", token: token, body: [
                    "offset": page * 20, "count": 20, "channel": "express",
                    "entry_source": "assistant_search",
                    "status_type": 0, "query_type": 0,
                ])
                rows += ParcelDecoder.duoduo(data)
                if data.rows("track_info_list").count < 20 { break }
            }
        } catch { failure = failure ?? error }
        if let failure, rows.isEmpty { throw failure }
        return rows
    }

    func identity(_ token: String) async throws -> ParcelIdentity {
        let data = try await call("express_trackbox/generate_identification_code", token: token,
                                  body: ["entry_source": "WX"])
        let seconds = (Double(data.text("expire_mills")) ?? 0) / 1000
        let expiry = seconds > 1_000_000_000 ? Date(timeIntervalSince1970: seconds)
            : Date.now.addingTimeInterval(seconds > 0 ? seconds : 180)
        return try ParcelIdentity(.barcode, data.text("identification_code"), expires: expiry)
    }
}
