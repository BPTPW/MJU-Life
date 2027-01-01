import Foundation

nonisolated struct Grade: Codable, Hashable, Identifiable {
    var id: Self { self }
    let title, code, score, credits, points, category, assessment: String

    struct Detail: Codable, Hashable {
        let label, value: String
    }

    // Optional to keep previously downloaded grade archives decodable.
    let details: [Detail]?

    init(_ row: JSONMap) throws {
        title = row.text("kcmc", "kcbmc")
        guard !title.isEmpty else { throw CampusError.malformed("无法识别成绩记录。") }
        code = row.text("kch", "kcbh")
        score = row.text("cj", "zscj", "cjfs")
        credits = row.text("xf", "xfzs")
        points = row.text("jd")
        category = row.text("kcxzmc", "kclbmc", "kcxz")
        assessment = row.text("khfsmc", "ksfsmc", "khfs")
        let columns = [
            ("ksxz", "成绩性质"), ("cjbz", "成绩备注"), ("xfjd", "学分绩点"), ("cjsfzf", "成绩作废"),
            ("pscj", "平时成绩"), ("qzcj", "期中成绩"), ("qmcj", "期末成绩"), ("sycj", "实验成绩"),
            ("sjcj", "实践成绩"), ("jsxm", "任课教师"), ("kkbmmc", "开课学院"), ("jxbmc", "教学班"),
            ("kcbj", "课程标记"), ("kclbmc", "课程类别"), ("kcgsmc", "课程归属"),
            ("sfxwkc", "学位课程"), ("jysmc", "教研室"),
        ]
        details = columns.compactMap { key, name in
            var text = row.text(key)
            guard !text.isEmpty else { return nil }
            if key == "cjsfzf" || key == "sfxwkc", let flag = row.flag(key) {
                text = flag ? "是" : "否"
            }
            return Detail(label: name, value: text)
        }
    }
}

extension AcademicClient {
    func grades(_ credentials: Credentials, term: Term) async throws -> [Grade] {
        try await withSession(credentials) { client in
            let index = "cjcx/cjcx_cxDgXscj.html?gnmkdm=N305005&layout=default"
            _ = try await client.school(index, referer: "xtgl/index_initMenu.html")
            let rows = try await client.pages(
                path: "cjcx/cjcx_cxXsgrcj.html?doType=query&gnmkdm=N305005",
                referer: index, term: term,
                fields: [("sfzgcj", ""), ("cxbkjgcj", ""), ("kcbj", ""), ("pkey", "")],
                gradeQuery: true
            )
            return try rows.map(Grade.init)
        }
    }
}
