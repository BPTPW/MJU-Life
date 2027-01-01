import Foundation

nonisolated struct Credentials: Codable, Sendable {
    let username: String
    let password: String
}

nonisolated struct CaptchaRequired: LocalizedError {
    let image: Data
    var errorDescription: String? { "请输入学校提供的图形验证码。" }
}

/// One instance per signed-in student. Starting a different login uses a fresh cookie jar.
actor AcademicClient {
    nonisolated enum Portal: Sendable {
        case academic, student

        var base: URL { self == .academic ? CampusHTTP.school : CampusHTTP.student }
        var login: URL {
            guard self == .student else { return CampusHTTP.login }
            let entry = base.appending(path: "teacher/xtgl/index/check.zf")
            return CampusHTTP.url(
                CampusHTTP.auth.appending(path: "login"),
                query: [("service", entry.absoluteString)]
            )
        }
    }

    private let portal: Portal
    private let transport: any HTTPTransport
    private var authenticated = false
    var submittingCheckIn = false
    private var pendingForm: CASForm?

    init(transport: any HTTPTransport = PrivateSession(), portal: Portal = .academic) {
        self.portal = portal
        self.transport = transport
    }

    nonisolated func studentSession() -> AcademicClient {
        AcademicClient(transport: transport, portal: .student)
    }

    func withSession<T: Sendable>(_ credentials: Credentials, code: String = "",
                                  operation: (isolated AcademicClient) async throws
                                      -> T) async throws -> T
    {
        // A fresh login already consumes our single attempt. Never retry rejected credentials.
        if authenticated {
            do { return try await operation(self) }
            catch CampusError.expired { authenticated = false }
        }
        try await login(credentials, code: code)
        authenticated = true
        do { return try await operation(self) }
        catch CampusError.expired {
            authenticated = false
            throw CampusError.expired
        }
    }

    func captcha() async throws -> Data {
        guard pendingForm != nil else { throw CampusError.verification }
        let url = CampusHTTP.url(CampusHTTP.auth.appending(path: "kaptcha"),
                                 query: [(
                                     "time",
                                     String(Int(Date.now.timeIntervalSince1970 * 1000))
                                 )])
        let result = try await fetch(
            CampusHTTP.request(url, referer: portal.login),
            authentication: true
        )
        guard CampusHTTP.sameOrigin(result.url, CampusHTTP.auth), !result.body.isEmpty,
              result.body.count < 1_000_000
        else { throw CampusError.verification }
        return result.body
    }

    private func login(_ credentials: Credentials, code: String) async throws {
        let form: CASForm
        if !code.isEmpty, let pendingForm {
            form = pendingForm
        } else {
            pendingForm = nil
            let page = try await fetch(CampusHTTP.request(portal.login), authentication: true)
            if CampusHTTP.sameOrigin(page.url, portal.base) {
                try await initializeMenu()
                return
            }
            form = try CASForm(html: page.html, page: page.url)
            let status = try await authData("v2/getKaptchaStatus")
            switch String(decoding: status, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            {
            case "false": break
            case "true":
                pendingForm = form
                throw try CaptchaRequired(image: await captcha())
            default: throw CampusError.verification
            }
        }

        let key = try CampusHTTP.json(await authData("v2/getPubKey"))
        var fields = form.fields
        fields["username"] = credentials.username
        fields["password"] = try CASPassword.encode(credentials.password, publicKey: key)
        fields["authcode"] = code
        pendingForm = nil
        let request = CampusHTTP.request(
            form.action,
            body: fields.sorted { $0.key < $1.key },
            referer: portal.login
        )
        let result = try await fetch(request, authentication: true)
        guard CampusHTTP.sameOrigin(result.url, portal.base), !isLoginPage(result) else {
            if result.html.contains("fm1") { throw CampusError.rejected }
            throw CampusError.verification
        }
        try await initializeMenu()
    }

    private func authData(_ path: String) async throws -> Data {
        let request = CampusHTTP.request(
            CampusHTTP.auth.appending(path: path),
            ajax: true,
            referer: portal.login
        )
        let reply = try await fetch(request, authentication: true)
        guard CampusHTTP.sameOrigin(reply.url, CampusHTTP.auth)
        else { throw CampusError.unsafeAddress }
        return reply.body
    }

    private func initializeMenu() async throws {
        if portal == .academic { _ = try await school("xtgl/index_initMenu.html") }
        else { _ = try await studentData("teacher/xtgl/login/getCurrentUser.zf") }
    }

    func school(_ path: String, form: [(String, String)]? = nil,
                referer: String? = nil) async throws -> HTTPReply
    {
        let url = URL(string: path, relativeTo: CampusHTTP.school)!.absoluteURL
        let ref = referer.flatMap { URL(string: $0, relativeTo: CampusHTTP.school)?.absoluteURL }
        let request = CampusHTTP.request(url, body: form, ajax: form != nil, referer: ref)
        return try await fetch(request)
    }

    func studentData(_ path: String, query: [(String, String)] = [],
                     form: [(String, String)]? = nil, json: Data? = nil,
                     multipart: (boundary: String, body: Data)? = nil,
                     allowBusinessError: Bool = false) async throws -> JSONMap
    {
        guard portal == .student else { throw CampusError.unsafeAddress }
        let base = CampusHTTP.student
        guard let endpoint = URL(string: path, relativeTo: base)?.absoluteURL,
              CampusHTTP.sameOrigin(endpoint, base), endpoint.path.hasPrefix("/zftal-xgxt-web/")
        else { throw CampusError.unsafeAddress }
        let url = query.isEmpty ? endpoint : CampusHTTP.url(endpoint, query: query)
        var request = CampusHTTP.request(url, body: form, ajax: true, referer: base)
        if let body = json ?? multipart?.body {
            request.httpMethod = "POST"
            request.httpBody = body
            let contentType = multipart
                .map { "multipart/form-data; boundary=\($0.boundary)" } ?? "application/json"
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
            request.setValue("https://xgxt.mju.edu.cn", forHTTPHeaderField: "Origin")
        }
        let root = try CampusHTTP.json(await fetch(request).body)
        if root.text("code") == "-3" { throw CampusError.expired }
        guard root.text("code") == "0" || allowBusinessError else {
            throw CampusError
                .malformed(root.text("msg").isEmpty ? "学工系统暂时无法完成此操作。" : root.text("msg"))
        }
        return root
    }

    func studentCookies() -> [HTTPCookie] {
        (transport as? PrivateSession)?.cookies(for: CampusHTTP.student) ?? []
    }

    private func isLoginPage(_ reply: HTTPReply) -> Bool {
        if reply.url.path.contains("login_slogin.html") { return true }
        let prefix = String(decoding: reply.body.prefix(256), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard prefix.hasPrefix("<") else { return false }
        let html = reply.html
        return html.contains("login_slogin.html") || html.contains("id=\"fm1\"") ||
            html.contains("name=\"password\"") || html.contains("统一身份认证登录")
    }

    private func fetch(_ initial: URLRequest,
                       authentication: Bool = false) async throws -> HTTPReply
    {
        var request = initial
        for _ in 0 ..< 12 {
            try Task.checkCancellation()
            guard let url = request.url else { throw CampusError.unsafeAddress }
            let cas = CampusHTTP.sameOrigin(url, CampusHTTP.auth)
            guard cas || CampusHTTP.sameOrigin(url, portal.base)
            else { throw CampusError.unsafeAddress }
            if !authentication &&
                (cas || url.path.contains("login_slogin.html")) { throw CampusError.expired }
            if authentication && request
                .httpBody != nil && (!cas || url.path != CampusHTTP.login.path)
            {
                throw CampusError.unsafeAddress
            }
            let reply = try await transport.send(request)
            guard CampusHTTP.sameOrigin(reply.url, url) else { throw CampusError.unsafeAddress }
            if !authentication && [401, 901].contains(reply.status) { throw CampusError.expired }
            if [301, 302, 303, 307, 308].contains(reply.status), let location = reply.location,
               let next = URL(string: location, relativeTo: url)?.absoluteURL
            {
                if request.httpBody != nil,
                   [307, 308]
                       .contains(reply.status) ||
                       (!authentication && portal == .student) { throw CampusError.unsafeAddress }
                request = CampusHTTP.request(next)
                continue
            }
            guard (200 ... 299).contains(reply.status)
            else { throw CampusError.unavailable(reply.status) }
            if !authentication && isLoginPage(reply) { throw CampusError.expired }
            return reply
        }
        throw CampusError.malformed("学校登录跳转次数过多，请稍后再试。")
    }
}
