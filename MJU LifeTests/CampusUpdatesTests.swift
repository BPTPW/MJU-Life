import Foundation
@testable import MJU_Life
import Testing

struct CampusUpdatesTests {
    let term = Term(year: 2026, semester: .autumn)

    @Test func weeklyChangesPairInOrder() {
        func schedule(_ weeks: [Int]) -> AcademicSchedule {
            AcademicSchedule(
                term: term, fetchedAt: .now,
                courses: [
                    Course(title: "物理", slot: CourseSlot(weekday: 2, first: 3, last: 4, weeks: weeks)),
                ]
            )
        }
        let rows = ScheduleChanges.messages(from: schedule([5, 9, 2, 1]), to: schedule([9, 4, 3]))
        #expect(rows.count == 3)
        #expect(rows[0].body.contains("原　第 1 周") && rows[0].body.contains("现　第 3 周"))
        #expect(rows[1].body.contains("原　第 2 周") && rows[1].body.contains("现　第 4 周"))
        #expect(rows[2].title == "课程移除 · 物理" && rows[2].body.contains("第 5 周"))
        #expect(ScheduleChanges.messages(from: schedule([1, 2]), to: schedule([2, 1])).isEmpty)
        #expect(ScheduleChanges.messages(from: nil, to: schedule([3])).isEmpty)
        var spring = schedule([3])
        spring.term = Term(year: 2026, semester: .spring)
        #expect(ScheduleChanges.messages(from: schedule([2]), to: spring).isEmpty)
    }

    @Test func examChangesAndGrades() throws {
        let a = Exam(title: "考试A", timeText: "待定", interval: nil)
        let b = Exam(title: "考试B", timeText: "待定", interval: nil)
        let c = Exam(title: "考试C", timeText: "待定", interval: nil)
        var updated = a
        updated.seat = "15"
        let changes = ScheduleChanges.messages(
            from: .init(term: term, fetchedAt: .now, exams: [a, b]),
            to: .init(term: term, fetchedAt: .now, exams: [updated, c])
        )
        #expect(changes.map(\.title) == ["考试调整 · 考试A", "考试移除 · 考试B", "新增考试 · 考试C"])
        let grade = try Grade(["kcbmc": "体育", "zscj": "通过", "xf": 2])
        #expect(grade.score == "通过" && grade.credits == "2")
    }

    @Test func gradePublications() throws {
        let math = try Grade(["kcmc": "数学", "kch": "A", "cj": "93", "jd": "4.3"])
        let pending = try Grade(["kcmc": "数学", "kch": "A", "cj": "待公布"])
        let revised = try Grade(["kcmc": "数学", "kch": "A", "cj": "94"])
        let pe = try Grade(["kcmc": "体育", "cj": "通过"])
        #expect(GradeChanges.messages(from: nil, to: [math], term: term).isEmpty)
        #expect(GradeChanges.messages(from: [], to: [pending], term: term).isEmpty)
        #expect(GradeChanges.messages(from: [], to: [pe], term: term).count == 1)
        let rows = GradeChanges.messages(from: [pending, pe], to: [pe, math], term: term)
        #expect(rows.count == 1)
        #expect(rows.first?.category == .grade && rows.first?.unread == true)
        #expect(rows.first?.body.contains("93") == true)
        #expect(GradeChanges.messages(from: [math, pe], to: [pe, revised], term: term).isEmpty)
        #expect(GradeChanges.messages(from: [math], to: [revised, math], term: term).count == 1)
    }

    @Test func thresholdAcrossRelaunch() throws {
        let entry = DirectoryEntry(id: "a", name: "一楼", subMenus: nil)
        let room = DormRoom(area: entry, building: entry, room: entry)
        func reading(_ value: Double) -> PowerReading {
            .init(room: room, remaining: value, history: [], historyAvailable: false, date: .now)
        }
        var state = PowerThreshold()
        #expect(state.check(reading(30)) != nil)
        state = try JSONDecoder().decode(PowerThreshold.self, from: JSONEncoder().encode(state))
        #expect(state.check(reading(22)) == nil)
        #expect(state.check(reading(30)) == nil)
        #expect(state.check(reading(31)) == nil)
        #expect(state.check(reading(29)) != nil)
    }

    @Test @MainActor func inboxDeduplicatesNotices() throws {
        let box = Inbox()
        let row = try StudentNotice([
            "id": 1, "status": 0, "content": "请假结果", "relationData": ["FBNR": "<p>已通过</p>"],
        ])
        box.receive([row, row])
        #expect(box.unread == 1)
        #expect(box.messages.first?.body == "已通过")
        #expect(box.markAllRead() == ["student-1"])
        #expect(box.markAllRead().isEmpty)
        box.receive([row])
        #expect(box.unread == 0)
    }

    @MainActor @Test func refreshIntervalsMigrateAndStayIndependent() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        struct LegacyInbox: Codable, Sendable {
            var owner = "sample"
            var messages: [CampusMessage] = []
            var imported = false
            var threshold = PowerThreshold()
            let lastSuccess: Date
            let fastUntil: Date
        }
        try ProtectedFile<LegacyInbox>(name: "messages.json", directory: directory)
            .write(LegacyInbox(lastSuccess: now, fastUntil: now))
        let inbox = Inbox(directory: directory)
        inbox.restore(owner: "sample", persistent: true)
        #expect(inbox.lastAttempt(.student) == now)
        #expect(inbox.lastAttempt(.academic) == now)

        let studentCheck = now.addingTimeInterval(20 * 60)
        #expect(RefreshWork.student.dueDate(lastAttempt: inbox.lastAttempt(.student),
                                            hasActiveApplications: true) == studentCheck)
        inbox.recordAttempt([.student], at: studentCheck)

        let reopened = Inbox(directory: directory)
        reopened.restore(owner: "sample", persistent: true)
        #expect(RefreshWork.academic.dueDate(lastAttempt: reopened.lastAttempt(.academic),
                                             hasActiveApplications: true) == now.addingTimeInterval(60 * 60))
        #expect(RefreshWork.student.dueDate(lastAttempt: reopened.lastAttempt(.student),
                                            hasActiveApplications: true) == now.addingTimeInterval(40 * 60))
        #expect(RefreshWork.student.dueDate(lastAttempt: reopened.lastAttempt(.student),
                                            hasActiveApplications: false) == now.addingTimeInterval(80 * 60))
        #expect(RefreshWork.applications.dueDate(lastAttempt: reopened.lastAttempt(.applications),
                                                 hasActiveApplications: true) == studentCheck)
        #expect(RefreshWork.student.runsAutomatically(signedIn: true, boundPower: true, background: true))
        #expect(!RefreshWork.applications.runsAutomatically(signedIn: true, boundPower: true, background: true))
        #expect(RefreshWork.applications.runsAutomatically(signedIn: true, boundPower: true, background: false))
        #expect(!RefreshWork.laundry.runsAutomatically(signedIn: true, boundPower: true, background: true))
        reopened.restore(owner: "other", persistent: true)
        #expect(reopened.lastAttempt(.student) == nil)
    }

    @Test func submissionUsesEditableFields() throws {
        let fields: [JSONMap] = [
            ["fieldCode": "xh", "defaultValue": "example", "hidden": true],
            [
                "fieldCode": "ks|js", "fieldName": "时间", "editType": "datetimerange", "editable": true,
                "rules": [["required": true]],
            ],
            ["fieldCode": "tel", "fieldName": "紧急联系人联系方式", "editable": true],
            ["fieldCode": "TIP-1", "defaultValue": "tip"],
        ]
        let data: JSONMap = [
            "groupFields": [["fields": fields]], "saveUrl": "/bizFlow/apply/{bizCode}.zf|JSON",
        ]
        let form = try StudentForm(data, service: .leave)
        #expect(form.sendJSON && form.supported)
        #expect(throws: CampusError.self) { try form.payload([:]) }
        let body = try form.payload(["ks|js": "2026-06-02 09:00:00~2026-06-02 16:00:00", "xh": "changed"])
        #expect(body["ks"] == "2026-06-02 09:00:00" && body["js"] == "2026-06-02 16:00:00")
        #expect(body["TIP-1"] == nil && body["xh"] == "example")
        #expect(form.fields[2].emergency == "phone")
    }
}

private actor ServiceTransport: HTTPTransport {
    var calls: [String] = []
    var matched = true
    func mismatch() { matched = false }
    func send(_ request: URLRequest) async throws -> HTTPReply {
        let url = try #require(request.url)
        calls.append(url.lastPathComponent)
        let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
        func ok(_ json: String) -> HTTPReply {
            .init(url: url, status: 200, body: Data(json.utf8), location: nil)
        }
        switch url.lastPathComponent {
        case "login":
            #expect(url.query?.contains("check.zf") == true)
            return .init(
                url: url, status: 302, body: Data(),
                location: CampusHTTP.student.appending(path: "teacher/xtgl/index/check.zf").absoluteString
            )
        case "check.zf": return ok("ok")
        case "getCurrentUser.zf": return ok(#"{"code":0,"data":{"yhm":"sample"}}"#)
        case "list.zf":
            #expect(url.query?.contains("currentPage=1") == true)
            return ok(#"{"code":0,"data":{"totalCount":1,"rows":[{"id":"1","content":"消息","status":0}]}}"#)
        case "applylist.zf":
            #expect(body.contains("bizCodes=qjsq"))
            if body.contains("underway") {
                return ok(
                    #"{"code":0,"data":{"rows":[{"ID":"a","CREATE_TIME":"2026-03-01","FLOW_STATUS":"underway"}]}}"#
                )
            }
            return ok(
                #"{"code":0,"data":{"rows":[{"ID":"b","CREATE_TIME":"2026-02-01","FLOW_STATUS":"finish"}]}}"#
            )
        case "qjsq.zf" where url.path.contains("bizDef"):
            return ok(#"{"code":0,"data":{"formCode":"qjsq"}}"#)
        case "default.zf":
            #expect(url.query == "dataId=xsxx")
            return ok(
                #"{"code":0,"data":{"groupFields":[{"fields":[{"fieldCode":"sy","editable":true}]}],"saveUrl":"/bizFlow/apply/{bizCode}.zf"}}"#
            )
        case "qjsq.zf":
            #expect(body == "sy=test")
            return ok(#"{"code":-3,"msg":"未登录"}"#)
        case "getUserInfo":
            #expect(request.value(forHTTPHeaderField: "token") == "sample")
            return ok(#"{"success":1,"rsObj":{"remainMoney":3.5}}"#)
        case "getOperList2":
            return ok(
                #"{"success":1,"rsObj":[{"deviceName":"1","defineUseStatusDetail":"洗衣中"},{"deviceName":"2","defineUseStatusDetail":"已完成","endTime":""}]}"#
            )
        case "getDevice":
            #expect(body == "deviceName=1")
            return ok(#"{"success":1,"rsObj":{"status":"02","leftMinutes":"20"}}"#)
        case "getRecharges", "getLogs":
            return ok(
                matched ? #"{"data":[{"uid":"11","mobile":"example","school":"校园"}]}"# : #"{"data":[]}"#
            )
        case "walletLogs": return ok(#"{"data":[{"money":0.2,"balance":8.8}]}"#)
        default: throw URLError(.badServerResponse)
        }
    }
}

extension CampusUpdatesTests {
    @Test func studentSessionAndNoWriteReplay() async throws {
        let service = ServiceTransport()
        let client = AcademicClient(transport: service, portal: .student)
        let credentials = Credentials(username: "sample", password: "example")
        let notices = try await client.studentNotices(credentials)
        #expect(notices.first?.unread == true)
        let rows = try await client.applications(credentials, service: .leave)
        #expect(rows.map(\.active) == [true, false])
        let before = await service.calls.count
        let updated = try await client.applicationUpdates(credentials, service: .leave, previous: rows)
        #expect(updated == rows)
        #expect(await service.calls.count == before + 1)
        let form = try await client.applicationForm(credentials, service: .leave)
        await #expect(throws: CampusError.expired) {
            try await client.submitApplication(credentials, form: form, values: ["sy": "test"])
        }
        let calls = await service.calls
        #expect(calls.count(where: { $0 == "qjsq.zf" }) == 2)
        #expect(calls.count(where: { $0 == "login" }) == 1)
    }

    @Test func serviceAccounts() async throws {
        let server = ServiceTransport()
        let api = CampusServices(transport: server)
        let washer = try await api.laundryAccount(.init(phone: "example", secret: "sample"))
        #expect(washer.running?.count == 1)
        #expect(washer.running?.first?.interval.duration == 1200)
        let water = AccountBinding(phone: "example", secret: "11")
        let summary = try await api.waterAccount(water)
        #expect(summary.fields.contains("最近流水余额　¥8.80"))
        await server.mismatch()
        await #expect(throws: CampusError.self) { try await api.waterAccount(water) }
        let calls = await server.calls
        #expect(calls.count(where: { $0 == "walletLogs" }) == 1)
    }
}

extension CampusUpdatesTests {
    @Test func departureFieldsFollowSelection() throws {
        let fields: [JSONMap] = [
            [
                "fieldCode": "sflx", "fieldName": "是否离校", "editType": "radio", "editable": true,
                "required": true,
                "options": [["value": "1", "label": "是"], ["value": "0", "label": "否"]],
            ],
            [
                "fieldCode": "address", "fieldName": "详细地址", "hidden": true, "editable": true,
                "required": true,
            ],
        ]
        let data: JSONMap = ["groupFields": [["fields": fields]], "saveUrl": "/bizFlow/apply/lxqxdj.zf"]
        let form = try StudentForm(data, service: .vacation)
        #expect(try form.payload(["sflx": "0", "address": "旧地址"])["address"] == nil)
        #expect(throws: CampusError.self) { try form.payload(["sflx": "1"]) }
        #expect(try form.payload(["sflx": "1", "address": "示例"])["address"] == "示例")
    }
}

@MainActor
extension CampusUpdatesTests {
    @Test func cacheReopensPerServiceAndOwner() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = ApplicationCache(directory: directory)
        let row = try StudentApplication(["ID": "abc", "FLOW_STATUS": "underway"])
        cache.restore(owner: "a")
        cache.replace([row], for: .leave, owner: "a")
        cache.replace([], for: .vacation, owner: "a")
        let reopened = ApplicationCache(directory: directory)
        reopened.restore(owner: "a")
        #expect(reopened.list(.leave, owner: "a") == [row])
        #expect(reopened.list(.vacation, owner: "a") == [])
        #expect(reopened.hasActiveApplications)
        reopened.replace([], for: .leave, owner: "a")
        reopened.restore(owner: "a")
        #expect(reopened.list(.leave, owner: "a") == [])
        #expect(!reopened.hasActiveApplications)
        reopened.restore(owner: "b")
        reopened.replace([row], for: .leave, owner: "a")
        #expect(reopened.list(.leave, owner: "b") == nil)
        reopened.replace([row], for: .leave, owner: "b")
        reopened.restore(owner: nil)
        reopened.restore(owner: "b")
        #expect(reopened.list(.leave, owner: "b") == nil)
    }
}

extension CampusUpdatesTests {
    @Test func nativeDeparturePaths() throws {
        let tree: [JSONMap] = [
            ["value": "p", "label": "省", "children": [["value": "c", "label": "市"]]],
        ]
        for code in ["area", "province|city", "last"] {
            let fields: [JSONMap] = [
                ["fieldCode": "leave", "fieldName": "是否离校", "editType": "radio", "editable": true],
                ["fieldCode": code, "fieldName": "离校去向", "hidden": true, "required": true,
                 "editType": code == "last" ? "custom" : "cascader", "customCode": "cascaderLast|test",
                 "options": ["options": tree]],
                ["fieldCode": "from", "fieldName": "离校时间", "editType": "date"],
                ["fieldCode": "to", "fieldName": "预计返校日期", "editType": "date"],
            ]
            let form = try StudentForm(["groupFields": [["fields": fields]],
                                        "saveUrl": "/bizFlow/apply/lxqxdj.zf"], service: .vacation)
            #expect(!form.requiresSchoolForm(["leave": "1"]))
            #expect(throws: CampusError.self) { try form.payload(["leave": "1", code: "p"]) }
            #expect(throws: CampusError.self) { try form.payload(["leave": "1", code: "p,x"]) }
            #expect(throws: CampusError.self) {
                try form.payload(["leave": "1", code: "p,c", "from": "2026-12-30", "to": "2026-12-29"])
            }
            let body = try form.payload(["leave": "1", code: "p,c"])
            if code == "area" { #expect(body[code] == "p,c") }
            if code == "last" { #expect(body[code] == "c") }
            if code == "province|city" { #expect(body["province"] == "p" && body["city"] == "c") }
            #expect(try form.payload(["leave": "0", code: "p,c"]) == ["leave": "0"])
        }
    }

    @Test func dateRangeStartsInCampusTime() {
        let field = StudentField(["fieldCode": "from|to", "editType": "datetimerange"])
        #expect(field.defaultDateValue(now: Date(timeIntervalSince1970: 25)) ==
            "1970-01-01 08:00:00~1970-01-01 09:00:00")
    }
}
