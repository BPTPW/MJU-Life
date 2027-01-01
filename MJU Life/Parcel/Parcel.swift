import Foundation

/// 声明顺序同时决定列表顺序和相同运单的字段优先级。
nonisolated enum ParcelPlatform: String, CaseIterable, Codable, Identifiable, Sendable {
    case cainiao = "菜鸟驿站"
    case duoduo = "多多驿站"
    case sf = "驿收发"
    case ruyi = "如意邻里"

    var id: String { rawValue }

    var accountName: String {
        switch self {
        case .cainiao: "淘宝"
        case .duoduo: "拼多多"
        case .sf: "顺丰"
        case .ruyi: "如意邻里"
        }
    }
}

nonisolated struct ParcelAccount: Codable, Equatable, Sendable {
    let platform: ParcelPlatform
    let preview: String
    let token: String

    init(platform: ParcelPlatform, number: String, token: String) {
        self.platform = platform
        preview = number.count > 4 ? "•••• " + number.suffix(4) : "已绑定"
        self.token = token
    }
}

nonisolated struct Parcel: Identifiable, Sendable {
    let id = UUID()
    let platform: ParcelPlatform
    var code = ""
    var tracking = ""
    var courier = ""
    var station = ""
    var address = ""
    var image = ""
    var goods = ""
    var arrived = ""

    var stationLabel: String { station.isEmpty ? platform.rawValue : station }

    static func merged(_ rows: [Parcel]) -> [Parcel] {
        var indices: [String: Int] = [:]
        var result: [Parcel] = []
        for platform in ParcelPlatform.allCases {
            for var row in rows where row.platform == platform {
                row.tracking = row.tracking.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = row.tracking.uppercased()
                if let index = indices[key] {
                    for field in [
                        \Self.code,
                        \.courier,
                        \.station,
                        \.address,
                        \.image,
                        \.goods,
                        \.arrived,
                    ]
                        where result[index][keyPath: field].isEmpty
                    {
                        result[index][keyPath: field] = row[keyPath: field]
                    }
                } else {
                    if !key.isEmpty { indices[key] = result.count }
                    result.append(row)
                }
            }
        }
        return result
    }
}

nonisolated struct ParcelIdentity: Sendable {
    enum Format: Sendable { case qr, barcode, image }
    let format: Format
    let content: String
    let expires: Date?

    init(
        _ format: Format,
        _ content: String,
        expires: Date? = Date.now.addingTimeInterval(180)
    ) throws {
        guard !content.isEmpty else { throw ParcelFailure.invalid }
        self.format = format
        self.content = content
        self.expires = expires
    }
}

nonisolated enum ParcelFailure: LocalizedError {
    case invalid, expired, limited, activation, verification, network

    var errorDescription: String? {
        switch self {
        case .invalid: "平台未返回有效数据，请稍后重试。"
        case .expired: "登录已失效，请在账号绑定中重新登录。"
        case .limited: "请求过于频繁，请稍后再试。"
        case .activation: "请先在手机淘宝中打开菜鸟驿站，激活后再试。"
        case .verification: "验证失败，请检查手机号和验证码后重试。"
        case .network: "暂时无法连接平台，请检查网络后重试。"
        }
    }

    static func message(_ error: Error) -> String {
        (error as? Self ?? .network).localizedDescription
    }
}
