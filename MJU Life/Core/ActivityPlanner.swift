import Foundation

nonisolated enum LaundryKind: String, Codable, CaseIterable, Identifiable {
    case washer = "洗衣", dryer = "烘干"
    var id: String { rawValue }
    var symbol: String { self == .washer ? "washer.fill" : "dryer.fill" }
}

nonisolated struct LaundryRun: Identifiable, Codable, Hashable {
    var id = UUID()
    let kind: LaundryKind
    let label: String
    let interval: DateInterval
    var machine: String? = nil
}

nonisolated struct CampusEvent: Identifiable, Hashable {
    enum Source: Hashable {
        case exam(Exam)
        case lesson(Course)
        case laundry(LaundryRun)
    }

    let source: Source
    let interval: DateInterval

    var id: String {
        switch source {
        case let .exam(exam): "exam:\(exam.id)"
        case let .lesson(course): "lesson:\(course.id):\(interval.start.timeIntervalSince1970)"
        case let .laundry(run): "laundry:\(run.id)"
        }
    }

    var priority: Int {
        switch source {
        case .exam: 0
        case .lesson: 1
        case .laundry: 2
        }
    }

    var category: String {
        switch source {
        case .exam: "考试"
        case .lesson: "课程"
        case let .laundry(run): run.kind.rawValue
        }
    }

    var symbol: String {
        switch source {
        case .exam: "pencil.and.list.clipboard"
        case .lesson: "graduationcap.fill"
        case let .laundry(run): run.kind.symbol
        }
    }

    var title: String {
        switch source {
        case let .exam(exam): exam.title
        case let .lesson(course): course.title
        case let .laundry(run): run.kind.rawValue + "计时"
        }
    }

    var location: String {
        switch source {
        case let .exam(exam):
            [exam.room, exam.seat.isEmpty ? "" : "\(exam.seat) 号座"]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
        case let .lesson(course): course.room
        case let .laundry(run): run.label
        }
    }

    func ongoing(_ now: Date) -> Bool { interval.start <= now && interval.end > now }
    func countdownTarget(at now: Date) -> Date { ongoing(now) ? interval.end : interval.start }
}

nonisolated enum ActivityPlanner {
    static let lead: TimeInterval = 30 * 60

    static func events(schedule: AcademicSchedule?, laundry: [LaundryRun],
                       now: Date) -> [CampusEvent]
    {
        var events = laundry.filter { $0.interval.end > now }.map {
            CampusEvent(source: .laundry($0), interval: $0.interval)
        }
        guard let schedule else { return events }
        // Include tomorrow to cover the 30-minute look-ahead across midnight.
        let afterTomorrow = CampusCalendar.adding(
            days: 2,
            to: CampusCalendar.calendar.startOfDay(for: now)
        )
        events += schedule.exams.compactMap { exam in
            guard let time = exam.interval, time.end > now,
                  time.start < afterTomorrow else { return nil }
            return CampusEvent(source: .exam(exam), interval: time)
        }
        for date in [now, CampusCalendar.adding(days: 1, to: now)] {
            let week = schedule.term.week(of: date)
            for course in schedule.meetings(week: week, weekday: CampusCalendar.weekday(date)) {
                guard let time = course.slot?.interval(day: date, periods: schedule.periods),
                      time.end > now else { continue }
                events.append(CampusEvent(source: .lesson(course), interval: time))
            }
        }
        return events
    }

    static func today(_ events: [CampusEvent], now: Date) -> [CampusEvent] {
        events.filter { event in
            event.interval.end > now && (event.ongoing(now) || CampusCalendar.calendar.isDate(
                event.interval.start,
                inSameDayAs: now
            ))
        }
        .sorted { a, b in
            if a.ongoing(now) != b.ongoing(now) { return a.ongoing(now) }
            if a.ongoing(now), a.priority != b.priority { return a.priority < b.priority }
            if a.interval.start != b.interval.start { return a.interval.start < b.interval.start }
            return (a.priority, a.id) < (b.priority, b.id)
        }
    }

    static func live(_ events: [CampusEvent], now: Date) -> CampusEvent? {
        events.filter { $0.interval.end > now && $0.interval.start <= now.addingTimeInterval(lead) }
            .min { a, b in
                (a.priority, a.interval.start, a.id) < (b.priority, b.interval.start, b.id)
            }
    }

    static func nextChange(_ events: [CampusEvent], after now: Date) -> Date {
        let midnight = CampusCalendar.adding(
            days: 1,
            to: CampusCalendar.calendar.startOfDay(for: now)
        )
        return events.reduce(midnight) { next, event in
            let start = event.interval.start
            return [start.addingTimeInterval(-lead), start, event.interval.end]
                .filter { $0 > now }
                .min()
                .map { min(
                    $0,
                    next
                ) } ?? next
        }
    }
}
