import Foundation

extension ParcelClient {
    private var ruyiBase: String { "https://mec.yto.net.cn/api/" }

    private func ruyi(_ path: String, query: [(String, String)] = [], post: Bool = false,
                      token: String? = nil, body: JSONMap? = nil) async throws -> JSONMap
    {
        var headers = ["source": "TB_WX_APPLET"]
        headers["jwt-token"] = token
        let base = body == nil ? ruyiBase :
            "https://yizhan.mamayz.com:49197/opYZAppPackage/rypackage/"
        let json = try await request(
            base + path,
            query: query,
            headers: headers,
            body: body,
            post: post
        )
        let status = json.text("status", "code")
        if ["401", "403"].contains(status) { throw ParcelFailure.expired }
        if json["data"] == nil || json["data"] is NSNull {
            if !["", "0", "200"].contains(status) ||
                (status.isEmpty && !json.text("msg", "message").isEmpty)
            {
                throw token == nil ? ParcelFailure.verification : ParcelFailure.invalid
            }
        }
        return json
    }

    func ruyiCaptcha() async throws -> (image: Data, random: String) {
        let json = try await ruyi("user/vcode")
        let fields = json.object("data").isEmpty ? json : json.object("data")
        guard let image = Self.decodeImage(fields.text("base64Img")),
              !fields.text("randValue").isEmpty
        else { throw ParcelFailure.invalid }
        return (image, fields.text("randValue"))
    }

    static func decodeImage(_ value: String) -> Data? {
        guard value.count < 6_000_000, let content = value.components(separatedBy: ",").last,
              !content.isEmpty else { return nil }
        return Data(base64Encoded: content, options: .ignoreUnknownCharacters)
    }

    func ruyiSend(phone: String, random: String, captcha: String) async throws {
        _ = try await ruyi("loginsendsms", query: [
            ("randValue", random), ("code", captcha), ("username", phone),
        ], post: true)
    }

    func ruyiLogin(phone: String, sms: String) async throws -> ParcelAccount {
        let json = try await ruyi("user/login", query: [
            ("username", phone), ("flag", "2"), ("smsCode", sms),
        ], post: true)
        let token = [json.object("data").text("token"), json["data"] as? String ?? "",
                     json.text("token", "jwt-token")].first { !$0.isEmpty }
        guard let token else { throw ParcelFailure.verification }
        return ParcelAccount(platform: .ruyi, number: phone, token: token)
    }

    func ruyiList(_ token: String) async throws -> [Parcel] {
        var parcels: [Parcel] = []
        var failure: Error?
        for path in ["waitAllOrderList", "queryCabinetByPhone"] {
            do {
                let body: JSONMap = path == "waitAllOrderList" ? ["flag": 1] : [:]
                let json = try await ruyi(path, token: token, body: body)
                parcels += ParcelDecoder.ruyi(json.object("data"))
            } catch { failure = error }
            try Task.checkCancellation()
        }
        if let failure, parcels.isEmpty { throw failure }
        var rows = Parcel.merged(parcels)
        for index in rows.indices where rows[index].code.isEmpty && !rows[index].tracking.isEmpty {
            try Task.checkCancellation()
            guard let json = try? await ruyi("order/orderDetailByWayBillNo",
                                             query: [("wayBillNo", rows[index].tracking)],
                                             token: token)
            else { continue }
            let base = json.object("baseOrderInfo")
            let detail = json.object("recieveOrderDetailResponse").object("value")
            let order = json.object("ocOrderDetailResponse")
            rows[index].code = [base.text("pickCode", "pickupCode"), detail.text("stationCode"),
                                order.text("stationCode")].first { !$0.isEmpty } ?? ""
            if rows[index].station.isEmpty {
                rows[index].station = detail.text("stationName", "siteName", "pointName")
            }
        }
        return rows
    }

    func ruyiIdentity(_ token: String) async throws -> ParcelIdentity {
        let json = try await ruyi("user/getPinCode", token: token)
        return try ParcelIdentity(.image, json.text("data"), expires: nil)
    }
}
