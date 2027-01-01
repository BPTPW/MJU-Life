import Foundation

nonisolated enum StudentService: String, Identifiable, Sendable {
    case leave = "qjsq"
    case vacation = "lxqxdj"
    case checkIn
    var id: String { rawValue }
    var title: String {
        switch self {
        case .leave: "请假"
        case .vacation: "假期去向登记"
        case .checkIn: "返校打卡"
        }
    }

    var applicationURL: URL {
        let url = URL(string: "https://xgxt.mju.edu.cn/apply/" + rawValue)!
        return self == .vacation ? CampusHTTP.url(url, query: [("dataId", "xsxx|&lxqxdj")]) : url
    }
}

nonisolated struct StudentApplication: Identifiable, Hashable, Codable {
    let id, instance, form, status, created, ended, stage: String
    var active: Bool { status == "underway" || status == "进行中" }
    var open: Bool { active || ["back", "wait", "cg"].contains(status) }
    var statusTitle: String {
        [
            "underway": "进行中", "back": "退回", "wait": "待激活", "cg": "草稿",
            "finish": "通过", "end": "不通过", "partFinish": "部分通过",
        ][status] ?? "状态待确认"
    }

    init(_ row: JSONMap) throws {
        id = row.text("ID", "id")
        instance = row.text("INSTANCE_ID", "instanceId", "instance_id")
        guard !id.isEmpty else { throw CampusError.malformed("学工系统返回的申请缺少编号。") }
        form = row.text("FORMCODE", "formCode")
        status = row.text("FLOW_STATUS", "flowStatus")
        created = row.text("CREATE_TIME", "createTime")
        ended = row.text("ENDTIME", "endTime")
        stage = row.text("ACTNAME", "actName")
    }
}

nonisolated struct StudentNotice: Sendable {
    let id, title, text: String
    let date: Date
    let unread: Bool

    init(_ row: JSONMap) throws {
        id = row.text("id")
        guard !id.isEmpty else { throw CampusError.malformed("学工系统返回的消息缺少编号。") }
        let detail = row["relationData"] as? JSONMap ?? [:]
        title = row.text("content").isEmpty ? detail.text("XWBT") : row.text("content")
        text = Self
            .plain(detail.text("FBNR").isEmpty ? row.text("detail", "message") : detail
                .text("FBNR"))
        date = Self.date(row.text("createTime")) ?? .distantPast
        unread = row.text("status") != "1"
    }

    static func date(_ value: String) -> Date? {
        if let timestamp = Double(value), timestamp > 1_000_000_000 {
            return Date(timeIntervalSince1970: timestamp > 9_999_999_999 ? timestamp / 1000 :
                timestamp)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = CampusCalendar.calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.date(from: value)
    }

    static func plain(_ html: String) -> String {
        html.replacingOccurrences(
            of: "<(br|/p|/div)[^>]*>", with: "\n", options: [.regularExpression, .caseInsensitive]
        )
        .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        .replacingOccurrences(of: "&nbsp;", with: " ")
        .replacingOccurrences(of: "&amp;", with: "&")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension AcademicClient {
    private func studentPages(
        _ path: String, fields: [(String, String)] = [],
        post: Bool = false
    ) async throws -> [JSONMap] {
        var result: [JSONMap] = []
        for index in 1 ... 100 {
            let values = fields + [("showCount", "50"), ("currentPage", String(index))]
            let root = try await studentData(
                path,
                query: post ? [] : values,
                form: post ? values : nil
            )
            guard let data = root["data"] as? JSONMap, let rows = data["rows"] as? [JSONMap] else {
                throw CampusError.malformed("学工系统没有返回有效列表。")
            }
            result += rows
            if let total = Int(data.text("totalCount")) {
                if result.count >= total { return result }
                if rows.isEmpty { break }
            } else if rows.count < 50 {
                return result
            }
        }
        throw CampusError.malformed("学工系统分页异常，请稍后重试。")
    }

    func studentNotices(_ credentials: Credentials) async throws -> [StudentNotice] {
        try await withSession(credentials) { client in
            try await client.studentPages("notification/list.zf").map(StudentNotice.init)
        }
    }

    func applications(_ credentials: Credentials, service: StudentService) async throws
        -> [StudentApplication]
    {
        try await applicationUpdates(credentials, service: service, previous: nil)
    }

    func applicationUpdates(
        _ credentials: Credentials, service: StudentService, previous: [StudentApplication]?
    ) async throws -> [StudentApplication] {
        try await withSession(credentials) { client in
            let active = try await client.studentPages(
                "bizFlow/applylist.zf",
                fields: [("bizCodes", service.rawValue), ("flowStatus", "underway,back,wait,cg")],
                post: true
            )
            .map(StudentApplication.init)
            let openIDs = Set(active.map(\.id))
            let finished: [StudentApplication]
            if let previous, !previous.contains(where: { $0.open && !openIDs.contains($0.id) }) {
                finished = previous.filter { !$0.open }
            } else {
                finished = try await client.studentPages(
                    "bizFlow/applylist.zf",
                    fields: [
                        ("bizCodes", service.rawValue),
                        ("flowStatus", "finish,end,partFinish"),
                    ], post: true
                )
                .map(StudentApplication.init)
            }
            var seen = Set<String>()
            return (active + finished)
                .filter { seen.insert($0.id).inserted }
                .sorted { ($0.created, $0.id) > ($1.created, $1.id) }
        }
    }

    func applicationForm(
        _ credentials: Credentials,
        service: StudentService,
        row: StudentApplication? = nil
    )
        async throws -> StudentForm
    {
        try await withSession(credentials) { client in
            let biz = service.rawValue
            let definition = try await client.studentData("bizDef/get/\(biz).zf")
            let formCode =
                row?.form.isEmpty == false
                    ? row!.form : (definition["data"] as? JSONMap)?.text("formCode") ?? ""
            guard formCode.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil else {
                throw CampusError.malformed("学工系统没有返回申请表编号。")
            }
            let dataID =
                row.map { "flow|\(biz)|\($0.instance)|\($0.id)" }
                    ?? (service == .vacation ? "xsxx|&lxqxdj" : "xsxx")
            let scene = row == nil ? "default" : "xssqck"
            let root = try await client.studentData(
                "dynamic/form/group/\(formCode)/\(scene).zf", query: [("dataId", dataID)]
            )
            guard let data = root["data"] as? JSONMap
            else { throw CampusError.malformed("未找到申请表。") }
            return try StudentForm(data, service: service)
        }
    }

    func submitApplication(_ credentials: Credentials, form: StudentForm, values: [String: String])
        async throws
    {
        // Authenticate before the write. An ambiguous response must never automatically replay a
        // submission.
        _ = try await withSession(credentials) {
            try await $0.studentData("teacher/xtgl/login/getCurrentUser.zf").text("code")
        }
        let payload = try form.payload(values)
        _ = try await studentData(
            form.submitPath, form: form.sendJSON ? nil : payload.map { ($0.key, $0.value) },
            json: form.sendJSON ? JSONEncoder().encode(payload) : nil
        )
    }

    func cancelLeaveApplication(_ credentials: Credentials, id: String) async throws {
        let bizCode = StudentService.leave.rawValue
        let (instanceID, taskID) = try await withSession(credentials) { client in
            let rows = try await client.studentPages(
                "bizFlow/applylist.zf",
                fields: [("bizCodes", bizCode), ("flowStatus", "underway")], post: true
            )
            guard let row = rows.first(where: {
                $0.text("ID", "id") == id && ["underway", "进行中"]
                    .contains($0.text("FLOW_STATUS", "flowStatus"))
            }) else {
                throw CampusError.malformed("这份请假申请已不在进行中，请返回列表查看最新状态。")
            }
            let instanceID = row.text("INSTANCE_ID", "instanceId", "instance_id")
            let taskID = row.text("TASKID", "taskId")
            guard !instanceID.isEmpty, taskID.range(
                of: "^[A-Za-z0-9_-]+$",
                options: .regularExpression
            ) != nil
            else {
                throw CampusError.malformed("学工系统未返回完整的办理信息，暂时无法取消申请。")
            }
            return (instanceID, taskID)
        }
        // Keep the write outside session retries.
        _ = try await studentData(
            "bizFlow/fallbackBySelf/\(taskID).zf",
            form: [("instanceId", instanceID), ("bizCode", bizCode)]
        )
    }
}
