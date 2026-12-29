import SwiftUI

struct CountdownText: View {
    let to: Date
    var showsDays = false
    @Environment(CampusNavigation.self) private var navigation: CampusNavigation?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static func display(_ seconds: Int, days: Bool) -> String {
        let duration = max(seconds, 0)
        let count = days ? duration / 86400 : 0
        let hours = duration / 3600 - count * 24
        let clock = String(format: "%02d:%02d:%02d", hours, (duration / 60) % 60, duration % 60)
        return count > 0 ? "\(count)天 " + clock : clock
    }

    var body: some View {
        let deadline = navigation?.systemTime(for: to) ?? to
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
            Text(verbatim: Self.display(seconds, days: showsDays))
                .monospacedDigit()
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(reduceMotion ? nil : .smooth(duration: 0.26), value: seconds)
                .lineLimit(1)
                .minimumScaleFactor(0.62)
                .accessibilityLabel(Text(deadline, style: .relative))
        }
    }
}

#Preview {
    CountdownText(to: .now.addingTimeInterval(3672)).font(.largeTitle.bold())
}
