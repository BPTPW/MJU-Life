import SwiftUI

enum MainTab: Hashable { case activity, study, student, life, settings }

enum Destination: Identifiable {
    case login, term, timer, power, washer, xiaoyi, water, parcel
    case courses([Course]), exam(Exam), run(LaundryRun)

    var id: String {
        switch self {
        case .login: "login"
        case .term: "term"
        case .timer: "timer"
        case .power: "power"
        case .washer: "washer"
        case .xiaoyi: "xiaoyi"
        case .water: "water"
        case .parcel: "parcel"
        case let .courses(rows): "courses" + rows.map(\.id).joined()
        case let .exam(exam): "exam" + exam.id
        case let .run(run): "run" + run.id.uuidString
        }
    }
}

@Observable @MainActor
final class CampusNavigation {
    var messages = false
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
        case let .exam(exam): destination = .exam(exam)
        case let .lesson(course): destination = .courses([course])
        case let .laundry(run): destination = .run(run)
        }
    }
}
