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

        var timeText: String {
            let style = Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: "zh_CN"),
                                         timeZone: TimeZone(identifier: "Asia/Shanghai")!)
            return start.formatted(style) + " – " + end.formatted(style)
        }
    }
}
