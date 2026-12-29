import Foundation

nonisolated struct SyncResult: Codable, Hashable {
    var schedule: AcademicSchedule
    var options: AcademicOptions?
    var grades: [Grade]?
}

extension AcademicClient {
    private static let courseIndex = "kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default"
    private static let examIndex = "kwgl/kscx_cxXsksxxIndex.html?gnmkdm=N358105&layout=default"

    func sync(_ credentials: Credentials, term: Term? = nil,
              code: String = "") async throws -> SyncResult
    {
        try await withSession(credentials, code: code) { client in
            try await client.fetchSchedule(requested: term)
        }
    }

    nonisolated static func resolveTerm(requested: Term?, options: AcademicOptions?,
                                        current: Term) -> Term
    {
        if let requested { return requested }
        guard let options, !options.contains(current) else { return current }
        return options.selected ?? current
    }

    private func fetchSchedule(requested: Term?) async throws -> SyncResult {
        let index = try await school(Self.courseIndex, referer: "xtgl/index_initMenu.html")
        let options = AcademicOptions.parse(index.html)
        // The form may already default to next semester during pre-registration.
        let term = Self.resolveTerm(requested: requested, options: options, current: .current())
        if let options, !options.contains(term) {
            throw CampusError.malformed("教务系统尚未开放该学期，请选择其他学期。")
        }

        let data = try await courseRequest("cxXsgrkb", term: term, field: ("kzlx", "ck"))
        var (schedule, campus) = try AcademicDecoder.schedule(data, term: term)
        if !campus.isEmpty {
            do {
                let times = try await courseRequest("cxRjc", term: term, field: ("xqh_id", campus))
                if let periods = AcademicDecoder.periods(times) {
                    schedule.periods = periods
                    schedule.usesStandardPeriods = false
                }
            } catch CampusError.expired { throw CampusError.expired }
            catch CampusError.unsafeAddress { throw CampusError.unsafeAddress }
            catch { try Task.checkCancellation() } // A missing clock table has a local fallback.
        }

        _ = try await school(Self.examIndex, referer: "xtgl/index_initMenu.html")
        let examRows = try await pages(
            path: "kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105",
            referer: Self.examIndex, term: term,
            fields: [("ksmcdmb_id", ""), ("kch", ""), ("kc", ""), ("ksrq", ""), ("kkbm_id", "")]
        )
        schedule.exams = try AcademicDecoder.unique(examRows.map(AcademicDecoder.exam)).sorted {
            ($0.interval?.start ?? .distantFuture) < ($1.interval?.start ?? .distantFuture)
        }
        schedule.fetchedAt = .now
        return SyncResult(schedule: schedule, options: options)
    }

    private func courseRequest(_ action: String, term: Term,
                               field: (String, String)) async throws -> Data
    {
        let form = [("xnm", String(term.year)), ("xqm", term.semester.rawValue), field]
        return try await school(
            "kbcx/xskbcx_\(action).html?gnmkdm=N2151",
            form: form,
            referer: Self.courseIndex
        ).body
    }

    func pages(path: String, referer: String, term: Term,
               fields: [(String, String)], gradeQuery: Bool = false) async throws -> [JSONMap]
    {
        var records: [JSONMap] = []
        let pageSize = gradeQuery ? 500 : 100
        for page in 1 ... 30 {
            let form = fields + [
                ("xnm", String(term.year)), ("xqm", term.semester.rawValue),
                ("_search", "false"), ("nd", String(Int(Date.now.timeIntervalSince1970 * 1000))),
                ("queryModel.showCount", String(pageSize)),
                ("queryModel.currentPage", String(page)),
                ("queryModel.sortName", gradeQuery ? "" : " "), ("queryModel.sortOrder", "asc"),
                ("time", String(page)),
            ]
            let response = try await school(path, form: form, referer: referer)
            let root: JSONMap
            if gradeQuery, (try? CampusHTTP.json(response.body)) == nil {
                let fallback = path + "&" + CampusHTTP.form(form)
                root = try CampusHTTP.json(await school(fallback, referer: referer).body)
            } else { root = try CampusHTTP.json(response.body) }
            let table = [root, root["data"] as? JSONMap, root["result"] as? JSONMap]
                .compactMap { $0 }
                .first { $0["items"] is [JSONMap] }
            guard let table, let rows = table["items"] as? [JSONMap] else {
                throw CampusError.malformed("教务系统没有返回有效的列表。")
            }
            try AcademicDecoder.validate(rows, term: term)
            records.append(contentsOf: rows)
            if table["totalPage"] != nil {
                guard let count = Int(table.text("totalPage")), count >= 0 else {
                    throw CampusError.malformed("无法确认教务数据总页数。")
                }
                if page >= count { return records }
            } else if rows.count < pageSize { return records }
        }
        throw CampusError.malformed("教务系统分页异常，未替换本地数据。")
    }
}
