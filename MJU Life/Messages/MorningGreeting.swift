import Foundation
import UserNotifications

struct MorningGreeting {
    static let enabledKey = "morningGreetingEnabled"
    @MainActor private static var revision = 0

    private let date: Date
    private let periods: Int
    private let exams: Int

    init(date: Date, schedule: AcademicSchedule?) {
        self.date = date
        guard let schedule else {
            periods = 0
            exams = 0
            return
        }
        let classes = schedule.classes(
            week: schedule.term.week(of: date), weekday: CampusCalendar.weekday(date)
        )
        var occupied = Set<Int>()
        for course in classes {
            guard let slot = course.slot, slot.first > 0, slot.first <= slot.last,
                  slot.last <= schedule.periods.count else { continue }
            occupied.formUnion(slot.first ... slot.last)
        }
        periods = occupied.count
        exams = schedule.exams.count { exam in
            guard let start = exam.interval?.start else { return false }
            return CampusCalendar.calendar.isDate(start, inSameDayAs: date)
        }
    }

    private var content: UNNotificationContent {
        let value = UNMutableNotificationContent()
        let weekday = CampusCalendar.weekdayLabel(date).dropFirst()
        value.title = "早上好！今天是\(CampusCalendar.dayLabel(date))星期\(weekday)"
        value.body = "今天共有\(periods)节课" + (exams > 0 ? "，\(exams)场考试" : "")
        value.sound = .default
        return value
    }

    // Each weekday occurs exactly once in the next seven mornings.
    private static let identifiers = (1 ... 7).map { "morning-greeting-\($0)" }

    @MainActor static func cancel() {
        revision += 1
        UNUserNotificationCenter.current()
            .removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    static func clearDelivered() {
        var delivered = identifiers
        #if DEBUG
            delivered.append(debugID)
        #endif
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: delivered)
    }

    @MainActor static func update(schedule: AcademicSchedule) async {
        guard UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true else {
            cancel()
            return
        }
        revision += 1
        let currentRevision = revision
        let center = UNUserNotificationCenter.current()
        let now = Date.now
        let today = CampusCalendar.time(8 * 60, on: now)
        let first = today > now ? today : CampusCalendar.adding(days: 1, to: today)
        for offset in 0 ..< 7 {
            // A settings change, logout or newer sync can supersede us during center.add.
            guard revision == currentRevision else { return }
            let date = CampusCalendar.adding(days: offset, to: first)
            let id = identifiers[CampusCalendar.weekday(date) - 1]
            let greeting = MorningGreeting(date: date, schedule: schedule)
            guard greeting.periods > 0 else {
                center.removePendingNotificationRequests(withIdentifiers: [id])
                continue
            }
            let components = CampusCalendar.calendar.dateComponents(
                [.calendar, .timeZone, .year, .month, .day, .hour, .minute], from: date
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(.init(
                identifier: id,
                content: greeting.content,
                trigger: trigger
            ))
        }
    }

    #if DEBUG
        private static let debugID = "morning-greeting-debug"

        func sendImmediately() async -> String? {
            let center = UNUserNotificationCenter.current()
            do {
                guard try await center.requestAuthorization(options: [.alert, .sound, .badge])
                else {
                    return "请在系统设置中允许闽江生活发送通知。"
                }
                try await center.add(.init(
                    identifier: Self.debugID,
                    content: content,
                    trigger: nil
                ))
                return nil
            } catch {
                return "未能发送问候通知，\(error.localizedDescription)"
            }
        }
    #endif
}
