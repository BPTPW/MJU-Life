import Foundation

nonisolated struct StudentField: Identifiable, Sendable {
    let id, label, kind, value, display: String
    let editable, required, hidden: Bool
    let choices: [Choice]

    struct Choice: Identifiable, Sendable {
        let id, label: String
    }

    var isRange: Bool { kind.hasSuffix("range") || id.contains("|") }
    var departureOnly: Bool {
        [
            "离校目的地", "离校时间", "离校去向", "详细地址", "离校交通工具", "离校车次/航班",
            "是否与监护人联系", "预计返校日期",
        ].contains(label)
    }

    var optionalUpload: Bool { kind == "upload" && !required }
    var emergency: String? {
        if label.contains("紧急联系人姓名") || label == "紧急联系人" { return "name" }
        if label.contains("紧急联系人联系方式") || label.contains("紧急联系人电话") { return "phone" }
        return nil
    }

    init(_ raw: JSONMap) {
        id = raw.text("fieldCode")
        label = raw.text("fieldName", "showName")
        kind = raw.text("editType").lowercased()
        hidden = raw.flag("hidden") == true || raw.text("showType") == "hidden"
        editable = raw.flag("editable") == true
        required =
            raw.flag("required") == true
            || (raw["rules"] as? [JSONMap])?.contains { $0.flag("required") == true } == true
        choices = (raw["options"] as? [JSONMap] ?? []).map {
            Choice(id: $0.text("value"), label: $0.text("label"))
        }
        let initial =
            (raw["defaultValue"] as? [String])?.joined(separator: kind.hasSuffix("range") ? "~" : ",")
            ?? raw.text("defaultValue")
        value = initial
        let text = raw.text("defaultLabel", "displayValue")
        display = StudentNotice.plain(
            text.isEmpty ? choices.first { $0.id == initial }?.label ?? initial : text)
    }
}

nonisolated struct StudentForm: Sendable {
    let fields: [StudentField]
    let submitPath: String
    let sendJSON: Bool
    let supported: Bool
    let service: StudentService

    init(_ data: JSONMap, service: StudentService) throws {
        self.service = service
        let groups = data["groupFields"] as? [JSONMap] ?? []
        var seen = Set<String>()
        fields = groups.flatMap { $0["fields"] as? [JSONMap] ?? [] }.map(StudentField.init)
            .filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        guard !fields.isEmpty else { throw CampusError.malformed("申请表暂未开放或缺少字段。") }
        let url = data.text("saveUrl").replacingOccurrences(of: "{bizCode}", with: service.rawValue)
        let parts = url.split(separator: "|").map(String.init)
        submitPath = "bizFlow/apply/\(service.rawValue).zf"
        sendJSON = parts.last?.lowercased() == "json"
        let allowedPaths = ["/" + submitPath, submitPath, "/zftal-xgxt-web/" + submitPath]
        supported =
            allowedPaths.contains(parts.first ?? "")
            && (parts.count == 1 || (parts.count == 2 && (sendJSON || parts.last == "urlencoded")))
            && fields.contains(where: \.editable)
            && !fields.contains {
                $0.editable && !$0.hidden && !$0.optionalUpload && !$0.departureOnly
                    && (["upload", "signature", "cascader", "cascaderlast", "table", "custom", "expression"]
                        .contains($0.kind)
                        || (["radio", "select", "checkbox"].contains($0.kind) && $0.choices.isEmpty)
                        || $0.id.hasPrefix("arr:"))
            }
    }

    private func leaving(_ values: [String: String]) -> Bool {
        guard service == .vacation, let choice = fields.first(where: { $0.label == "是否离校" }) else {
            return false
        }
        let id = values[choice.id] ?? choice.value
        let label = choice.choices.first { $0.id == id }?.label ?? id
        return ["是", "离校", "1", "true"].contains(label)
    }

    func visible(_ field: StudentField, values: [String: String]) -> Bool {
        if service == .vacation && field.departureOnly { return leaving(values) }
        return !field.hidden
    }

    func requiresSchoolForm(_ values: [String: String]) -> Bool {
        guard supported else { return true }
        if leaving(values) {
            let extra = fields.filter(\.departureOnly)
            return extra.isEmpty
                || extra.contains {
                    ["cascader", "cascaderlast", "custom", "table"].contains($0.kind)
                        || (["select", "radio"].contains($0.kind) && $0.choices.isEmpty)
                        || ($0.required && !$0.editable && $0.value.isEmpty)
                }
        }
        return false
    }

    func payload(_ values: [String: String]) throws -> [String: String] {
        guard !requiresSchoolForm(values) else { throw CampusError.malformed("此表单包含学校专用控件，请使用学校表单。") }
        var body: [String: String] = [:]
        for field in fields where !field.id.hasPrefix("NOTSAVE") && !field.id.hasPrefix("TIP-") {
            if service == .vacation && field.departureOnly && !leaving(values) { continue }
            let editing = field.editable && visible(field, values: values)
            let input = editing ? values[field.id] ?? field.value : field.value
            if editing && ["请假事由", "备注"].contains(field.label) && input.count > 500 {
                throw CampusError.malformed("\(field.label)不能超过 500 字。")
            }
            let parts = input.components(separatedBy: "~")
            if editing && field.required
                && (parts.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    || (field.isRange && parts.count != 2))
            {
                throw CampusError.malformed("请填写\(field.label)。")
            }
            if editing && field.isRange, parts.count == 2, !parts[1].isEmpty, parts[0] > parts[1] {
                throw CampusError.malformed("结束时间不能早于开始时间。")
            }
            if field.id.contains("|") {
                for (index, code) in field.id.components(separatedBy: "|").enumerated() {
                    body[code] = index < parts.count ? parts[index] : ""
                }
            } else {
                body[field.id] = input
            }
        }
        return body
    }
}
