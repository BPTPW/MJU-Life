import Foundation

nonisolated extension StudentField {
    struct Choice: Identifiable, Sendable {
        let id, label: String
        var children: [Choice] = []

        static func parse(_ source: Any?) -> [Choice] {
            if let string = source as? String,
               let decoded = try? JSONSerialization.jsonObject(with: Data(string.utf8))
            {
                return parse(decoded)
            }
            if let config = source as? JSONMap {
                return parse(config["options"] ?? config["data"])
            }
            return (source as? [JSONMap] ?? []).compactMap { item in
                let code = item.text("value")
                let label = item.text("label")
                guard !code.isEmpty, !label.isEmpty else { return nil }
                return Choice(id: code, label: label, children: parse(item["children"]))
            }
        }

        static func options(_ raw: JSONMap, label: String) -> [Choice] {
            let options = parse(raw["options"])
            guard options.isEmpty else { return options }
            let labels: [String]
            switch label {
            case "是否离校", "是否与监护人联系": labels = ["否", "是"]
            case "离校目的地": labels = ["回家", "出游", "其它"]
            default: return []
            }
            return labels.enumerated().map { Choice(id: String($0.offset), label: $0.element) }
        }

        func path(to leaf: String) -> [String]? {
            if children.isEmpty && id == leaf { return [id] }
            for child in children {
                if let path = child.path(to: leaf) { return [id] + path }
            }
            return nil
        }
    }

    var isCascade: Bool { kind == "cascader" || kind == "cascaderlast" }
    var missingOptions: Bool {
        (isCascade || ["radio", "select", "checkbox"].contains(kind)) && choices.isEmpty
    }

    func levels(_ selection: String) -> [[Choice]] {
        var result = [choices]
        for key in selection.split(separator: ",") {
            guard let item = result.last?.first(where: { $0.id == key }),
                  !item.children.isEmpty
            else {
                break
            }
            result.append(item.children)
        }
        return result
    }

    func validatedPath(_ input: String) throws -> [String] {
        let keys = input.components(separatedBy: ",")
        let options = levels(input)
        guard keys.count == options.count,
              zip(keys, options).allSatisfy({ key, list in list.contains { $0.id == key } }),
              !id.contains("|") || keys.count == id.components(separatedBy: "|").count
        else { throw CampusError.malformed("请完整选择\(label)。") }
        return keys
    }

    var dateFormatter: DateFormatter {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = CampusCalendar.calendar.timeZone
        format.dateFormat = dateFormat
        return format
    }

    func defaultDateValue(now: Date) -> String {
        let start = CampusCalendar.calendar.dateInterval(of: .minute, for: now)?.start ?? now
        let format = dateFormatter
        let parts = value.components(separatedBy: "~")
        func parse(_ raw: String) -> Date? {
            format.date(from: raw) ?? format.date(from: raw + ":00")
        }
        let first = parse(parts[0]) ?? start
        guard isRange else { return format.string(from: first) }
        let last = parts.count == 2 ? parse(parts[1]) : nil
        return format.string(from: first) + "~" + format
            .string(from: last ?? first.addingTimeInterval(3600))
    }
}
