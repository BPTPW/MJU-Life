import Foundation

nonisolated struct StudentField: Identifiable, Sendable {
    let id, label, kind, value, display: String
    let editable, required, hidden: Bool
    let choices: [Choice]

    struct Choice: Identifiable, Sendable {
        let id, label: String
    }

    var isRange: Bool { kind.hasSuffix("range") || id.contains("|") }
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
        editable = raw.flag("editable") == true && !hidden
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

    init(_ data: JSONMap, service: StudentService) throws {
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
                $0.editable && !$0.optionalUpload
                    && (["upload", "signature", "cascader", "cascaderlast", "table", "custom", "expression"]
                        .contains($0.kind)
                        || (["radio", "select", "checkbox"].contains($0.kind) && $0.choices.isEmpty)
                        || $0.id.hasPrefix("arr:"))
            }
    }

    func payload(_ values: [String: String]) throws -> [String: String] {
        guard supported else { throw CampusError.malformed("此表单包含学校专用控件，请使用学校表单。") }
        var body: [String: String] = [:]
        for field in fields where !field.id.hasPrefix("NOTSAVE") && !field.id.hasPrefix("TIP-") {
            let input = field.editable ? values[field.id] ?? field.value : field.value
            let parts = input.components(separatedBy: "~")
            if field.editable && field.required
                && (parts.contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    || (field.isRange && parts.count != 2))
            {
                throw CampusError.malformed("请填写\(field.label)。")
            }
            if field.editable && field.isRange, parts.count == 2, !parts[1].isEmpty, parts[0] > parts[1] {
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
