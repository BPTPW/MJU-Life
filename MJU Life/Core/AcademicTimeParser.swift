import Foundation

nonisolated enum CampusError: LocalizedError, Equatable {
    case malformed(String)
    case expired
    case verification
    case rejected
    case unsafeAddress
    case unavailable(Int)
    case localStorage

    var errorDescription: String? {
        switch self {
        case let .malformed(detail): detail
        case .expired: "教务登录已失效，请重新登录。"
        case .verification: "学校要求额外验证，请在统一身份认证页面完成验证后重试。"
        case .rejected: "登录未成功，请核对学号、密码和验证码。"
        case .unsafeAddress: "服务返回了未受信任的地址，已停止请求。"
        case let .unavailable(status): "服务暂时不可用（HTTP \(status)），请稍后重试。"
        case .localStorage: "无法访问本机安全存储，请解锁设备后重试。"
        }
    }
}

nonisolated extension String {
    func captures(_ pattern: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let result = regex.firstMatch(in: self, range: NSRange(startIndex..., in: self))
        else { return nil }
        return (1 ..< result.numberOfRanges).map { index in
            guard let range = Range(result.range(at: index), in: self) else { return "" }
            return String(self[range])
        }
    }
}

nonisolated enum AcademicTimeParser {
    static func weeks(_ value: String) throws -> [Int] {
        var result = Set<Int>()
        let text = value.filter { !$0.isWhitespace }
        for segment in text.components(separatedBy: CharacterSet(charactersIn: ",，、;；")) {
            guard let parts = segment
                .captures(#"^第?(\d{1,2})(?:[-~～至—–](\d{1,2}))?周?(?:[（(]([单双])周?[)）])?$"#),
                let start = Int(parts[0])
            else {
                throw CampusError.malformed("无法识别课程周次，请检查教务课表。")
            }
            let end = Int(parts[1]) ?? start
            guard start > 0, end >= start, end <= 54 else {
                throw CampusError.malformed("课程周次超出范围。")
            }
            for week in start ... end
                where parts[2].isEmpty || parts[2] == (week.isMultiple(of: 2) ? "双" : "单")
            {
                result.insert(week)
            }
        }
        guard !result.isEmpty else { throw CampusError.malformed("教务系统没有返回有效周次。") }
        return result.sorted()
    }

    static func slot(day: String, periods: String, weeks: String) throws -> CourseSlot {
        let text = periods.filter { !$0.isWhitespace }
        guard let weekday = Int(day), (1 ... 7).contains(weekday),
              let parts = text.captures(#"^第?(\d{1,2})(?:[-~～至—–](\d{1,2}))?节?$"#),
              let first = Int(parts[0]), (1 ... 12).contains(first),
              let last = Int(parts[1].isEmpty ? parts[0] : parts[1]), (first ... 12).contains(last)
        else { throw CampusError.malformed("无法识别上课星期或节次。") }
        return try CourseSlot(weekday: weekday, first: first, last: last, weeks: self.weeks(weeks))
    }

    static func minutes(_ text: String) -> Int? {
        guard let parts = text.captures(#"^(\d{1,2})[:：](\d\d)(?::00)?$"#),
              let hour = Int(parts[0]), (0 ... 23).contains(hour),
              let minute = Int(parts[1]), (0 ... 59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    static func exam(_ text: String) -> DateInterval? {
        let pattern =
            #"(\d{4})[-/.年](\d{1,2})[-/.月](\d{1,2})日?\s*(?:[（(]?(?:星期|周)[一二三四五六日天][）)]?)?\s*[（(]?(\d{1,2}[:：]\d\d(?::00)?)\s*[-–—~～至]\s*(\d{1,2}[:：]\d\d(?::00)?)"#
        guard let parts = text.captures(pattern),
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = CampusCalendar.date(year, month, day),
              let from = minutes(parts[3]), let to = minutes(parts[4]), to > from
        else { return nil }
        return DateInterval(
            start: CampusCalendar.time(from, on: date),
            end: CampusCalendar.time(to, on: date)
        )
    }
}
