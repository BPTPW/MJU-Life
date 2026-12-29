import Foundation

nonisolated struct Grade: Codable, Hashable {
    let title, code, score, credits, points, category, assessment: String

    init(_ row: JSONMap) throws {
        title = row.text("kcmc", "kcbmc")
        guard !title.isEmpty else { throw CampusError.malformed("无法识别成绩记录。") }
        code = row.text("kch", "kcbh")
        score = row.text("cj", "zscj", "cjfs")
        credits = row.text("xf", "xfzs")
        points = row.text("jd", "xfjd")
        category = row.text("kcxzmc", "kclbmc", "kcxz")
        assessment = row.text("khfsmc", "ksfsmc", "khfs")
    }
}

extension AcademicClient {
    func grades(_ credentials: Credentials, term: Term) async throws -> [Grade] {
        try await withSession(credentials) { client in
            let index = "cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default"
            _ = try await client.school(index, referer: "xtgl/index_initMenu.html")
            let rows = try await client.pages(path: "cjcx/cjcx_cxXsgrcj.html?gnmkdm=N305000",
                                              referer: index, term: term, fields: [("kcmc", "")], gradeQuery: true)
            return try rows.map(Grade.init)
        }
    }
}
