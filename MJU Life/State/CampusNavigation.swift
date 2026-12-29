import SwiftUI

enum MainTab: Hashable { case activity, study, life, settings }

enum Destination: Identifiable {
    case login, term, timer, power, washer, chargers
    case courses([Course]), exam(Exam), run(LaundryRun)

    var id: String {
        switch self {
        case .login: "login"
        case .term: "term"
        case .timer: "timer"
        case .power: "power"
        case .washer: "washer"
        case .chargers: "chargers"
        case .courses(let rows): "courses" + rows.map(\.id).joined()
        case .exam(let exam): "exam" + exam.id
        case .run(let run): "run" + run.id.uuidString
        }
    }
}

@Observable @MainActor
final class CampusNavigation {
    var tab: MainTab = .activity
    var destination: Destination?
    private(set) var now: Date = .now
    var liveIssue: String?

    #if DEBUG
    private(set) var simulatedOffset: TimeInterval?

    func setSimulatedTime(_ date: Date, systemNow: Date = .now) {
        simulatedOffset = date.timeIntervalSince(systemNow)
        now = date
    }

    func restoreSystemTime(systemNow: Date = .now) {
        simulatedOffset = nil
        now = systemNow
    }
    #endif

    var isSimulatingTime: Bool {
        #if DEBUG
        simulatedOffset != nil
        #else
        false
        #endif
    }

    func appTime(at systemTime: Date = .now) -> Date {
        #if DEBUG
        systemTime.addingTimeInterval(simulatedOffset ?? 0)
        #else
        systemTime
        #endif
    }

    func systemTime(for appTime: Date) -> Date {
        #if DEBUG
        appTime.addingTimeInterval(-(simulatedOffset ?? 0))
        #else
        appTime
        #endif
    }

    @discardableResult
    func refreshTime() -> Date {
        now = appTime()
        return now
    }

    func show(_ event: CampusEvent) {
        switch event.source {
        case .exam(let exam): destination = .exam(exam)
        case .lesson(let course): destination = .courses([course])
        case .laundry(let run): destination = .run(run)
        }
    }
}
