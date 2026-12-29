import Foundation

nonisolated enum AcademicDecoder {
    static func schedule(_ data: Data, term: Term) throws -> (AcademicSchedule, campus: String) {
        let object = try CampusHTTP.json(data)
        guard let rows = object["kbList"] as? [JSONMap] else {
            throw CampusError.malformed("未能读取完整课表，请确认教务系统是否开放查询。")
        }
        let extras: [JSONMap]
        if object["sjkList"] == nil || object["sjkList"] is NSNull { extras = [] }
        else if let list = object["sjkList"] as? [JSONMap] { extras = list }
        else { throw CampusError.malformed("未能识别实践课安排。") }
        try validate(rows + extras, term: term)
        let student = object["xsxx"] as? JSONMap ?? [:]
        let profile = StudentProfile(name: student.text("XM", "xm", "name", "xsxm"),
                                     college: student.text("JGMC", "jgmc", "xymc", "XYMC"),
                                     className: student.text("BJ", "bj", "bjmc", "BJMC"),
                                     major: student.text("ZYMC", "zymc"))
        let courses = try rows.map { try course($0, extra: false) }
        let other = try extras.map { try course($0, extra: true) }
        let campus = rows.lazy.map { $0.text("xqh_id") }.first { !$0.isEmpty } ?? ""
        return (
            AcademicSchedule(
                term: term,
                fetchedAt: Date(),
                profile: profile,
                courses: unique(courses),
                extras: unique(other)
            ),
            campus
        )
    }

    static func validate(_ rows: [JSONMap], term: Term) throws {
        for row in rows {
            let year = row.text("xnm")
            let semester = row.text("xqm")
            guard year.isEmpty || year == String(term.year),
                  semester.isEmpty || semester == term.semester.rawValue
            else {
                throw CampusError.malformed("教务返回的学期与所选学期不一致，未替换原数据。")
            }
        }
    }

    private static func course(_ row: JSONMap, extra: Bool) throws -> Course {
        let title = row.text("kcmc", "kcbmc")
        guard !title.isEmpty else { throw CampusError.malformed("课表中存在缺少名称的课程。") }
        let weeks = extra ? row.text("qsjsz", "zcd") : row.text("zcd")
        var course = Course(title: title, weekText: weeks,
                            teacher: extra ? row.text("jsxm", "xm") : row.text("xm", "jsxm"),
                            room: extra ? row.text("jxdd", "cdmc") : row.text("cdmc", "jxdd"),
                            campus: row.text("xqmc"), code: row.text("kch"),
                            group: row.text("jxbmc"),
                            credits: row.text("xf"), category: row.text("kcxz", "kclbmc", "kclb"),
                            assessment: row.text("khfsmc"), mode: row.text("skfsmc"),
                            adjusted: row.flag("jxbsftkbj") == true)
        if extra {
            course.extraKind = row.flag("sfsjk") == true ? "实践课程" : "其他课程"
            course.arrangement = row.text("sksj")
        } else {
            course.slot = try AcademicTimeParser.slot(
                day: row.text("xqj"),
                periods: row.text("jcs", "jc"),
                weeks: weeks
            )
        }
        return course
    }

    static func periods(_ data: Data) -> [ClassPeriod]? {
        guard let rows = try? JSONSerialization.jsonObject(with: data) as? [JSONMap],
              (8 ... 12).contains(rows.count) else { return nil }
        var periods = ClassPeriod.standard
        for (index, row) in rows.enumerated() {
            guard let start = AcademicTimeParser.minutes(row.text("qssj")),
                  let end = AcademicTimeParser.minutes(row.text("jssj")), end > start,
                  index == 0 || periods[index - 1].end <= start else { return nil }
            periods[index] = ClassPeriod(start: start, end: end)
        }
        if rows.count < 12, periods[rows.count - 1].end > periods[rows.count].start { return nil }
        return periods
    }

    static func exam(_ row: JSONMap) throws -> Exam {
        let title = row.text("kcmc", "kcbmc")
        guard !title.isEmpty else { throw CampusError.malformed("未能识别考试科目。") }
        var text = row.text("kssj", "ksrq")
        let day = row.text("ksrq")
        if !day.isEmpty, text != day, !text.contains(day), AcademicTimeParser.exam(text) == nil {
            text = day + " " + text
        }
        return Exam(title: title, timeText: text, interval: AcademicTimeParser.exam(text),
                    room: row.text("cdmc", "jxdd", "jsmc"), campus: row.text("cdxqmc", "xqmc"),
                    seat: row.text("zwh"), name: row.text("ksmc", "ksxz", "kslx"),
                    method: row.text("ksfs"), notes: row.text("ksbz", "bz"),
                    teacher: row.text("jsxm", "xm"),
                    code: row.text("kch"), college: row.text("xymc", "kkxy"))
    }

    static func unique<T: Identifiable>(_ items: [T]) -> [T] {
        var seen: Set<T.ID> = []
        return items.filter { seen.insert($0.id).inserted }
    }
}
