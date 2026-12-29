import Foundation
import Testing
@testable import MJU_Life

private actor StubCampus: HTTPTransport {
    enum Mode { case standard, expired, captcha, unexpectedRedirect }
    var mode: Mode = .standard
    private(set) var logins = 0
    private(set) var pages: [Int] = []
    private(set) var validForm = false

    func switchMode(_ next: Mode) { mode = next }

    func send(_ request: URLRequest) async throws -> HTTPReply {
        let url = try #require(request.url)
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        func reply(_ text: String, status: Int = 200, location: String? = nil) -> HTTPReply {
            HTTPReply(url: url, status: status, body: Data(text.utf8), location: location)
        }
        switch url.lastPathComponent {
        case "login" where request.httpMethod == "POST":
            logins += 1
            validForm = url.query == "v=1" && body.contains("execution=a%2Bb%3D") && body.contains("password=32ddc7") &&
                body.contains("_eventId=submit") && !body.contains("test-only") && !body.contains("disabledToken")
            return reply("", status: 302, location: CampusHTTP.entry.absoluteString)
        case "login":
            if mode == .unexpectedRedirect { return reply("", status: 302, location: "https://untrusted.invalid/login") }
            return reply("""
                <form action='login?v=1 ' id="fm1" method="POST">
                <input type=hidden value='a+b=' name=execution />
                <input type='hidden' disabled name="disabledToken"><input name='password'></form>
                <form id=fm2 method=post><input name=password></form>
                """)
        case "getKaptchaStatus": return reply(mode == .captcha ? "true" : "false")
        case "getPubKey":
            return reply(#"{"modulus":"\#(String(repeating: "f", count: 128))","exponent":"10001"}"#)
        case "kaptcha": return reply("image")
        case "zfiotlogin", "index_initMenu.html": return reply("<html>OK</html>")
        case "xskbcx_cxXskbcxIndex.html":
            if mode == .expired { return reply("", status: 901) }
            return reply("""
                <select id=xnm><option value=2026 selected>2026</option></select>
                <select name='xqm'><option value=3 selected>1</option>
                <option value="12">2</option><option disabled value=16>3</option></select>
                """)
        case "xskbcx_cxXsgrkb.html":
            return reply(#"{"kbList":[{"kcmc":"课程","xqh_id":1,"xqj":3,"jc":"1-2节","zcd":"1-5周(单)","jxbsftkbj":1}],"sjkList":[{"kcmc":"实验","sfsjk":"1"}],"xsxx":{"XM":"同学"}}"#)
        case "xskbcx_cxRjc.html": return reply("[]")
        case "cjcx_cxDgXscj.html":
            #expect(request.httpMethod == "GET")
            #expect(url.query == "gnmkdm=N305005&layout=default")
            return reply("<html>OK</html>")
        case "cjcx_cxXsgrcj.html":
            #expect(request.httpMethod == "POST")
            #expect(url.absoluteString == "http://jwgl.mju.edu.cn/jwglxt/cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005")
            #expect(request.value(forHTTPHeaderField: "Referer")?.hasSuffix("cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default") == true)
            let page = pages.count + 1
            pages.append(page)
            let fields = Set(body.components(separatedBy: "&"))
            for pair in ["xnm=2026", "xqm=3", "sfzgcj=", "cxbkjgcj=", "kcbj=", "pkey=", "_search=false",
                         "queryModel.currentPage=\(page)", "queryModel.showCount=15", "time=\(page - 1)"] {
                #expect(fields.contains(pair))
            }
            return reply(#"{"totalPage":2,"items":[{"kcmc":"课程","jd":4,"xfjd":12,"jsxm":"任课老师"}]}"#)
        case "kscx_cxXsksxxIndex.html" where request.httpMethod == "POST":
            guard request.value(forHTTPHeaderField: "X-Requested-With") == "XMLHttpRequest",
                  body.contains("xnm=2026"), body.contains("xqm=3") else { return reply("", status: 400) }
            let page = body.contains("currentPage=1") ? 1 : 2
            pages.append(page)
            return reply(#"{"totalPage":"2","items":[{"kcmc":"考试\#(page)","kssj":"待定","zwh":3}]}"#)
        case "kscx_cxXsksxxIndex.html": return reply("<html>OK</html>")
        default: return reply("", status: 400)
        }
    }
}

struct AcademicClientTests {
    let demo = Credentials(username: "sample", password: "test-only")

    @Test func preferCalendarOverPreRegistrationDefault() {
        let current = Term(year: 2026, semester: .autumn)
        let future = Term(year: 2026, semester: .spring)
        let options = AcademicOptions(years: [2026], semesters: [.autumn, .spring], selected: future)
        #expect(AcademicClient.resolveTerm(requested: nil, options: options, current: current) == current)
        #expect(AcademicClient.resolveTerm(requested: future, options: options, current: current) == future)
        #expect(AcademicClient.resolveTerm(requested: nil, options: options,
                                           current: Term(year: 2027, semester: .autumn)) == future)
    }

    @Test func passwordInteroperability() throws {
        let key: JSONMap = ["modulus": String(repeating: "f", count: 128), "exponent": "10001"]
        // Output from the supplied synchronization project's public-key routine, using a synthetic key.
        #expect(try CASPassword.encode("test-only", publicKey: key) ==
            "32ddc7a58c08a5d19177528867ce598e1f4d41d6dd212cbb9fa17e30f962254f7e51e6a4291291fb49e627f285f4c80f4465d7844eadd842c6c6a797b629f57a")
        #expect(throws: CampusError.self) { try CASPassword.encode("test", publicKey: [:]) }
    }

    @Test func gradeQueryAndDetails() async throws {
        let server = StubCampus()
        let rows = try await AcademicClient(transport: server).grades(demo, term: Term(year: 2026, semester: .autumn))
        #expect(await server.pages == [1, 2])
        #expect(rows.count == 2)
        #expect(rows.first?.points == "4")
        #expect(rows.first?.details?.map(\.value) == ["12", "任课老师"])
    }

    @Test func readScheduleAndRetryOnlyOnce() async throws {
        let server = StubCampus()
        let client = AcademicClient(transport: server)
        let result = try await client.sync(demo, term: Term(year: 2026, semester: .autumn))
        #expect(await server.validForm)
        #expect(await server.pages == [1, 2])
        #expect(result.options?.semesters == [.autumn, .spring])
        #expect(result.schedule.term.id == "2026-3")
        #expect(result.schedule.courses.first?.adjusted == true)
        #expect(result.schedule.extras.first?.extraKind == "实践课程")
        #expect(result.schedule.courseWeeks == [1, 3, 5])
        #expect(result.schedule.exams.map(\.seat) == ["3", "3"])
        #expect(result.schedule.exams.allSatisfy { $0.interval == nil })
        #expect(result.schedule.usesStandardPeriods)
        await server.switchMode(.expired)
        await #expect(throws: CampusError.expired) { try await client.sync(demo) }
        #expect(await server.logins == 2)
    }

    @Test func captchaStopsBeforeLogin() async throws {
        let server = StubCampus()
        await server.switchMode(.captcha)
        let client = AcademicClient(transport: server)
        await #expect(throws: CaptchaRequired.self) { try await client.sync(demo) }
        #expect(await server.logins == 0)
        _ = try await client.sync(demo, term: Term(year: 2026, semester: .autumn), code: "1234")
        #expect(await server.logins == 1)
    }

    @Test func restrictCredentialsAndOrigins() async throws {
        let server = StubCampus()
        await server.switchMode(.unexpectedRedirect)
        await #expect(throws: CampusError.unsafeAddress) { try await AcademicClient(transport: server).sync(demo) }
        #expect(await server.logins == 0)
        let form = #"<form id=fm1 method=post action="http://jwgl.mju.edu.cn/authserver/login"></form>"#
        #expect(throws: CampusError.unsafeAddress) { try CASForm(html: form, page: CampusHTTP.login) }
        #expect(CampusHTTP.login.scheme == "https")
        #expect(CampusHTTP.school.scheme == "http")
        #expect(CampusHTTP.form([("a", "a+# &=")]) == "a=a%2B%23%20%26%3D")
    }
}
