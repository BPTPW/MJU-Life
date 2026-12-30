import Foundation

nonisolated struct StudentProfile: Codable, Hashable {
    var name = ""
    var college = ""
    var className = ""
    var major = ""
}

nonisolated struct CourseSlot: Codable, Hashable {
    var weekday: Int
    var first: Int
    var last: Int
    var weeks: [Int]

    var periodText: String { first == last ? "第 \(first) 节" : "第 \(first)–\(last) 节" }

    func interval(day: Date, periods: [ClassPeriod]) -> DateInterval? {
        guard first > 0, last >= first, last <= periods.count else { return nil }
        let start = CampusCalendar.time(periods[first - 1].start, on: day)
        let end = CampusCalendar.time(periods[last - 1].end, on: day)
        guard end > start else { return nil }
        return DateInterval(start: start, end: end)
    }
}

nonisolated struct Course: Identifiable, Codable, Hashable {
    var title: String
    var slot: CourseSlot? = nil
    var weekText = ""
    var teacher = ""
    var room = ""
    var campus = ""
    var code = ""
    var group = ""
    var credits = ""
    var category = ""
    var assessment = ""
    var mode = ""
    var adjusted = false
    var extraKind = ""
    var arrangement = ""

    var colorKey: String { title + "|" + teacher }
    var location: String { [campus, room].filter { !$0.isEmpty }.joined(separator: " ") }
    var id: String {
        let range = slot.map { "\($0.weekday).\($0.first).\($0.last)" } ?? arrangement
        return [colorKey, code, group, location, weekText, range, extraKind, String(adjusted)]
            .joined(separator: "|")
    }
}

nonisolated struct Exam: Identifiable, Codable, Hashable {
    var title: String
    var timeText: String
    var interval: DateInterval?
    var room = ""
    var campus = ""
    var seat = ""
    var name = ""
    var method = ""
    var notes = ""
    var teacher = ""
    var code = ""
    var college = ""

    var id: String { [title, code, name, timeText, location, seat].joined(separator: "|") }
    var location: String { [campus, room].filter { !$0.isEmpty }.joined(separator: " ") }
}

nonisolated struct AcademicSchedule: Codable, Hashable {
    var term: Term
    var fetchedAt: Date
    var profile = StudentProfile()
    var courses: [Course] = []
    var extras: [Course] = []
    var courseColors: [String: Int]?
    var exams: [Exam] = []
    var periods: [ClassPeriod] = ClassPeriod.standard
    var usesStandardPeriods = true

    var courseWeeks: Set<Int> { Set(courses.flatMap { $0.slot?.weeks ?? [] }) }
    var examWeeks: Set<Int> {
        Set(exams.compactMap { $0.interval.map { term.week(of: $0.start) } })
    }

    var weekRange: ClosedRange<Int> {
        let weeks = courseWeeks.union(examWeeks)
        return min(1, weeks.min() ?? 1) ... max(22, weeks.max() ?? 22)
    }

    func classes(week: Int, weekday: Int) -> [Course] {
        let rows = courses
            .filter { $0.slot?.weekday == weekday && $0.slot?.weeks.contains(week) == true }
        return rows.sorted { ($0.slot?.first ?? 0) < ($1.slot?.first ?? 0) }
    }
}

extension DateInterval {
    var timeText: String { "\(CampusCalendar.clock(start)) – \(CampusCalendar.clock(end))" }
    func isOngoing(at date: Date) -> Bool { start <= date && date < end }
}
