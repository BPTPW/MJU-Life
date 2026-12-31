import Foundation

typealias JSONMap = [String: Any]

nonisolated extension Dictionary where Key == String, Value == Any {
    func text(_ keys: String...) -> String {
        for key in keys {
            let text: String
            switch self[key] {
            case let raw as String: text = raw.split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            case let number as NSNumber: text = number.stringValue
            default: continue
            }
            if !text.isEmpty { return text }
        }
        return ""
    }

    func flag(_ key: String) -> Bool? {
        switch text(key).lowercased() {
        case "true", "1", "yes": true
        case "false", "0", "no": false
        default: nil
        }
    }
}

nonisolated enum CampusHTTP {
    static let auth = URL(string: "https://authserver.mju.edu.cn/authserver/")!
    static let student = URL(string: "https://xgxt.mju.edu.cn/zftal-xgxt-web/")!
    static let school = URL(string: "http://jwgl.mju.edu.cn/jwglxt/")!
    static let entry = URL(string: "/sso/zfiotlogin", relativeTo: school)!.absoluteURL
    static let login = url(
        auth.appending(path: "login"),
        query: [("service", entry.absoluteString)]
    )

    static func url(_ base: URL, query: [(String, String)]) -> URL {
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: true)!
        parts.percentEncodedQuery = form(query)
        return parts.url!
    }

    static func form(_ fields: [(String, String)]) -> String {
        let allowed =
            CharacterSet(
                charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"
            )
        func encode(_ item: String) -> String {
            item.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        return fields.map { encode($0.0) + "=" + encode($0.1) }.joined(separator: "&")
    }

    static func request(_ url: URL, body: [(String, String)]? = nil, ajax: Bool = false,
                        referer: URL? = nil) -> URLRequest
    {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: 20
        )
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        request.setValue(
            ajax ? "application/json, text/javascript, */*; q=0.01" :
                "text/html,application/xhtml+xml,*/*",
            forHTTPHeaderField: "Accept"
        )
        if ajax { request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With") }
        if let body {
            request.httpMethod = "POST"
            request.setValue(
                "application/x-www-form-urlencoded;charset=UTF-8",
                forHTTPHeaderField: "Content-Type"
            )
            request.httpBody = Data(form(body).utf8)
            if let scheme = url.scheme, let host = url.host {
                request.setValue("\(scheme)://\(host)", forHTTPHeaderField: "Origin")
            }
        }
        if let referer, sameOrigin(url, referer) {
            request.setValue(referer.absoluteString, forHTTPHeaderField: "Referer")
        }
        return request
    }

    static func sameOrigin(_ url: URL, _ trusted: URL) -> Bool {
        url.user == nil && url.password == nil && url.scheme == trusted.scheme &&
            url.host?.lowercased() == trusted.host && url.port == trusted.port
    }

    static func json(_ data: Data) throws -> JSONMap {
        guard let result = try? JSONSerialization.jsonObject(with: data) as? JSONMap
        else { throw CampusError.malformed("服务返回的数据格式有变，请稍后重试。") }
        return result
    }
}

nonisolated struct HTTPReply: Sendable {
    let url: URL
    let status: Int
    let body: Data
    let location: String?
    var jwt: String? = nil
    var html: String { String(decoding: body, as: UTF8.self) }
}

nonisolated protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> HTTPReply
}

/// The owner checks every redirect explicitly. Cookies live only in this session.
final nonisolated class PrivateSession: NSObject, HTTPTransport, URLSessionTaskDelegate {
    private let session: URLSession

    override init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.httpCookieAcceptPolicy = .always
        configuration.timeoutIntervalForResource = 30
        session = URLSession(configuration: configuration)
        super.init()
    }

    deinit { session.invalidateAndCancel() }

    func cookies(for url: URL) -> [HTTPCookie] {
        session.configuration.httpCookieStorage?.cookies(for: url) ?? []
    }

    func store(_ cookie: HTTPCookie) {
        session.configuration.httpCookieStorage?.setCookie(cookie)
    }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let (data, response) = try await session.data(for: request, delegate: self)
        guard let response = response as? HTTPURLResponse, let url = response.url else {
            throw URLError(.badServerResponse)
        }
        return HTTPReply(url: url, status: response.statusCode, body: data,
                         location: response.value(forHTTPHeaderField: "Location"),
                         jwt: response.value(forHTTPHeaderField: "jwt-token"))
    }

    func urlSession(_: URLSession, task _: URLSessionTask,
                    willPerformHTTPRedirection _: HTTPURLResponse,
                    newRequest _: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void)
    {
        completionHandler(nil)
    }
}
