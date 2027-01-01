#if DEBUG
    import SwiftUI

    @MainActor
    enum Examples {
        static func schedule(now: Date = .now) -> AcademicSchedule {
            let calendar = CampusCalendar.calendar
            let start = CampusCalendar.adding(days: -56, to: CampusCalendar.monday(containing: now))
            let term = Term(
                year: calendar.component(.year, from: start),
                semester: .autumn,
                start: start
            )
            let subjects = [
                ("高等数学", "林老师", "1A203"), ("大学英语", "王老师", "3B101"),
                ("程序设计", "陈老师", "2A305"), ("设计基础", "何老师", "艺楼201"),
                ("数据结构", "周老师", "1B307"), ("体育", "黄老师", "田径场"),
                ("线性代数", "刘老师", "2B102"), ("大学物理", "李老师", "3A206"),
            ]
            func lesson(
                _ index: Int,
                _ day: Int,
                _ first: Int,
                _ last: Int,
                _ weeks: [Int] = Array(1 ... 16)
            ) -> Course {
                let (title, teacher, room) = subjects[index]
                return Course(
                    title: title,
                    slot: CourseSlot(weekday: day, first: first, last: last, weeks: weeks),
                    weekText: weeks.count == 1 ? "第\(weeks[0])周" : "1–16周",
                    teacher: teacher,
                    room: room,
                    campus: "校本部",
                    code: "MJU0\(index + 1)",
                    group: "示例班 01",
                    credits: "3.0",
                    category: "必修",
                    assessment: "考试",
                    mode: "面授",
                    adjusted: index == 3
                )
            }
            let lessons = [
                lesson(0, 1, 1, 2), lesson(1, 1, 3, 4), lesson(5, 1, 7, 8),
                lesson(3, 2, 3, 4), lesson(4, 2, 5, 6), lesson(2, 2, 9, 10),
                lesson(6, 3, 1, 2), lesson(7, 3, 5, 6), lesson(0, 4, 3, 4),
                lesson(2, 4, 5, 8), lesson(1, 5, 1, 2), lesson(4, 5, 5, 6),
                lesson(3, 6, 3, 4), lesson(6, 2, 6, 7, [10]), lesson(4, 3, 9, 12, [10]),
            ]
            func exam(_ index: Int, _ date: Date, _ seat: Int) -> Exam {
                let (name, teacher, room) = subjects[index]
                let span = DateInterval(start: date, duration: 90 * 60)
                return Exam(title: name, timeText: span.timeText, interval: span, room: room,
                            campus: "校本部", seat: String(seat), name: "期末考试", method: "闭卷",
                            notes: "请提前入场，携带学生证。", teacher: teacher)
            }
            return AcademicSchedule(
                term: term, fetchedAt: now,
                profile: StudentProfile(
                    name: "林小江",
                    college: "计算机学院",
                    className: "软件工程 1 班",
                    major: "软件工程"
                ),
                courses: lessons, extras: [Course(
                    title: "专业实践",
                    weekText: "17–18周",
                    teacher: "陈老师",
                    extraKind: "实践课程"
                )],
                exams: [
                    exam(4, now.addingTimeInterval(18 * 60), 15),
                    exam(
                        0,
                        CampusCalendar.time(540, on: CampusCalendar.adding(days: 1, to: now)),
                        7
                    ),
                    exam(
                        1,
                        CampusCalendar.time(870, on: CampusCalendar.adding(days: 2, to: now)),
                        23
                    ),
                    exam(
                        2,
                        CampusCalendar.time(540, on: CampusCalendar.adding(days: 5, to: now)),
                        9
                    ),
                    exam(6, now.addingTimeInterval(-86400), 12),
                    Exam(title: "大学物理", timeText: "时间待定", interval: nil),
                ], usesStandardPeriods: false
            )
        }

        static let applications = [
            try! StudentApplication(["ID": "sample", "FLOW_STATUS": "underway",
                                     "CREATE_TIME": "2026-09-07 09:00", "ACTNAME": "辅导员审核"]),
            try! StudentApplication(["ID": "sample2", "FLOW_STATUS": "finish",
                                     "CREATE_TIME": "2026-06-11 15:00",
                                     "ENDTIME": "2026-06-11 17:15"]),
        ]

        static func application(_ service: StudentService, detail: Bool) -> StudentForm {
            let fields: [JSONMap] = service == .vacation ? [
                ["fieldCode": "leave", "fieldName": "是否离校", "editType": "radio",
                 "editable": true, "required": true, "defaultValue": "1"],
                [
                    "fieldCode": "purpose",
                    "fieldName": "离校目的地",
                    "editType": "radio",
                    "required": true,
                ],
                ["fieldCode": "depart", "fieldName": "离校时间", "editType": "date", "required": true],
                ["fieldCode": "area", "fieldName": "离校去向", "editType": "cascader", "required": true,
                 "options": [["value": "a", "label": "福建省", "children": [
                     ["value": "b", "label": "福州市", "children": [["value": "c", "label": "闽侯县"]]],
                 ]]]],
                ["fieldCode": "address", "fieldName": "详细地址", "required": true],
                ["fieldCode": "vehicle", "fieldName": "离校交通工具", "editType": "select",
                 "options": [["value": "1", "label": "火车"], ["value": "2", "label": "汽车"]]],
                ["fieldCode": "number", "fieldName": "离校车次/航班"],
                [
                    "fieldCode": "guardian",
                    "fieldName": "是否与监护人联系",
                    "editType": "radio",
                    "required": true,
                ],
                ["fieldCode": "back", "fieldName": "预计返校日期", "editType": "date", "required": true],
                ["fieldCode": "name", "fieldName": "紧急联系人姓名", "editable": true, "required": true],
                ["fieldCode": "phone", "fieldName": "紧急联系人联系方式", "editable": true, "required": true],
            ] : [
                ["fieldCode": "type", "fieldName": "请假类型",
                 "editable": true, "editType": "select", "defaultValue": detail ? "a" : "",
                 "options": [["value": "a", "label": "事假"],
                             ["value": "b", "label": "病假"]]],
                ["fieldCode": "start|end", "fieldName": "起止时间", "editType": "datetimerange",
                 "editable": true, "required": true,
                 "defaultValue": detail ? "2026-09-08 08:00~2026-09-08 17:00" : ""],
                ["fieldCode": "reason", "fieldName": "备注", "editable": true],
            ]
            return try! StudentForm(
                ["groupFields": [["fields": fields]], "saveUrl": "/bizFlow/apply/{bizCode}.zf"],
                service: service
            )
        }

        static let run = LaundryRun(kind: .washer, label: "一区 2A · 二层",
                                    interval: DateInterval(
                                        start: .now.addingTimeInterval(-720),
                                        duration: 2400
                                    ))
    }

    extension View {
        func exampleEnvironment(signedIn: Bool = true) -> some View {
            let academic = AcademicStore()
            let life = LifeStore(ephemeral: true)
            if signedIn {
                academic.showExample(Examples.schedule())
                life.start(Examples.run)
            }
            return environment(academic)
                .environment(life)
                .environment(CampusNavigation())
                .environment(\.locale, Locale(identifier: "zh_CN"))
                .environment(\.timeZone, CampusCalendar.calendar.timeZone)
        }
    }
#endif
