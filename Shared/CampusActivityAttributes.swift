import ActivityKit
import Foundation

nonisolated struct CampusActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Hashable, Codable, Sendable {
        let title: String
        let category: String
        let symbol: String
        let location: String
        let start: Date
        let end: Date
        #if DEBUG
            /// Offset for displaying the campus schedule when system dates drive a simulated
            /// countdown.
            var simulatedOffset: TimeInterval?
        #endif

        var timeText: String {
            let style = Date.FormatStyle(
                date: .omitted,
                time: .shortened,
                locale: Locale(identifier: "zh_CN"),
                timeZone: TimeZone(identifier: "Asia/Shanghai")!
            )
            #if DEBUG
                if let simulatedOffset {
                    return start.addingTimeInterval(simulatedOffset).formatted(style) + " – "
                        + end.addingTimeInterval(simulatedOffset).formatted(style)
                }
            #endif
            return start.formatted(style) + " – " + end.formatted(style)
        }
    }
}
