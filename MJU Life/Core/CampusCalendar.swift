import Foundation

/// All school dates use the campus time zone, even when the phone travels.
nonisolated enum CampusCalendar {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        calendar.locale = Locale(identifier: "zh_CN")
        calendar.firstWeekday = 2
        return calendar
    }()

    static func date(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        let components = DateComponents(year: year, month: month, day: day)
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    static func adding(days: Int, to date: Date) -> Date {
        calendar.date(byAdding: .day, value: days, to: date)!
    }

    /// Monday is 1, Sunday is 7.
    static func weekday(_ date: Date) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7 + 1
    }

    static func monday(containing date: Date) -> Date {
        adding(days: 1 - weekday(date), to: calendar.startOfDay(for: date))
    }

    static func dayDistance(_ start: Date, _ end: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start),
                                to: calendar.startOfDay(for: end))
            .day ?? 0
    }

    static func minute(_ date: Date) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    static func time(_ minutes: Int, on day: Date) -> Date {
        calendar.startOfDay(for: day).addingTimeInterval(Double(minutes * 60))
    }

    static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    static func clock(_ date: Date) -> String { clock(minute(date)) }

    static func shortDate(_ date: Date) -> String {
        "\(calendar.component(.month, from: date))/\(calendar.component(.day, from: date))"
    }

    static func dayLabel(_ date: Date, year: Bool = false) -> String {
        let prefix = year ? "\(calendar.component(.year, from: date))年" : ""
        return prefix +
            "\(calendar.component(.month, from: date))月\(calendar.component(.day, from: date))日"
    }

    static let weekdays = ["周一", "周二", "周三", "周四", "周五", "周六", "周日"]
    static func weekdayLabel(_ date: Date) -> String { weekdays[weekday(date) - 1] }
}

nonisolated enum Semester: String, Codable, CaseIterable, Identifiable {
    case autumn = "3", spring = "12", summer = "16"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .autumn: "第一学期"
        case .spring: "第二学期"
        case .summer: "第三学期"
        }
    }
}

nonisolated struct Term: Identifiable, Codable, Hashable {
    let year: Int
    let semester: Semester
    var start: Date

    var id: String { "\(year)-\(semester.rawValue)" }
    var label: String { "\(year)–\(year + 1) 学年 · \(semester.title)" }
    var firstMonday: Date { CampusCalendar.monday(containing: start) }

    init(year: Int, semester: Semester, start: Date? = nil) {
        self.year = year
        self.semester = semester
        let fallback: Date
        switch semester {
        case .autumn:
            fallback = year == 2026
                ? CampusCalendar.date(2026, 8, 31)!
                : CampusCalendar.date(year, 9, 1)!
        case .spring: fallback = CampusCalendar.date(year + 1, 2, 15)!
        case .summer: fallback = CampusCalendar.date(year + 1, 7, 1)!
        }
        self.start = CampusCalendar.calendar.startOfDay(for: start ?? fallback)
    }

    static func current(at date: Date = .now) -> Term {
        let year = CampusCalendar.calendar.component(.year, from: date)
        let autumn = Term(year: year, semester: .autumn)
        let spring = Term(year: year - 1, semester: .spring)
        if date >= autumn.firstMonday { return autumn }
        if date >= spring.firstMonday { return spring }
        return Term(year: year - 1, semester: .autumn)
    }

    func week(of date: Date) -> Int {
        Int(floor(Double(CampusCalendar.dayDistance(firstMonday, date)) / 7)) + 1
    }

    func date(week: Int, weekday: Int = 1) -> Date {
        CampusCalendar.adding(days: (week - 1) * 7 + weekday - 1, to: firstMonday)
    }

    func days(in week: Int) -> [Date] { (1 ... 7).map { date(week: week, weekday: $0) } }
}

nonisolated struct ClassPeriod: Codable, Hashable {
    let start: Int
    let end: Int
    var from: String { CampusCalendar.clock(start) }
    var to: String { CampusCalendar.clock(end) }

    static let standard: [ClassPeriod] = (0 ..< 12).map { i in
        let base = [510, 840, 1110][i / 4]
        let start = base + (i % 4) * 55 + (i == 2 || i == 3 ? 10 : 0)
        return ClassPeriod(start: start, end: start + 45)
    }
}
