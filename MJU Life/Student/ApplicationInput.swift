import SwiftUI

struct ApplicationInput: View {
    let field: StudentField
    @Binding var value: String
    private var title: String { field.label + (field.required ? " *" : "") }

    var body: some View {
        if field.missingOptions {
            LabeledContent(title, value: "学校未提供选项")
        } else if field.isCascade {
            VStack(alignment: .leading) {
                Text(title)
                ForEach(Array(field.levels(value).enumerated()), id: \.offset) { index, options in
                    Picker(levelName(index), selection: pathBinding(index)) {
                        Text("请选择").tag("")
                        ForEach(options) { Text($0.label).tag($0.id) }
                    }.accessibilityIdentifier("region-\(index)")
                }
            }
        } else if field.kind == "checkbox" {
            VStack(alignment: .leading) {
                Text(title)
                ForEach(field.choices) { choice in
                    Toggle(
                        choice.label,
                        isOn: Binding(
                            get: { value.components(separatedBy: ",").contains(choice.id) },
                            set: { on in
                                var keys = value.components(separatedBy: ",").filter {
                                    !$0.isEmpty && $0 != choice.id
                                }
                                if on { keys.append(choice.id) }
                                value = keys.joined(separator: ",")
                            }
                        )
                    )
                }
            }
        } else if !field.choices.isEmpty {
            Picker(title, selection: $value) {
                Text("请选择").tag("")
                ForEach(field.choices) { Text($0.label).tag($0.id) }
            }
        } else if field.isDate {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                dateInput(0)
                if field.isRange {
                    Divider()
                    dateInput(1)
                }
            }
        } else {
            VStack(alignment: .leading) {
                Text(title)
                TextField("请输入", text: $value, axis: .vertical)
                    .keyboardType(field.emergency == "phone" ? .phonePad : .default)
                if ["请假事由", "备注"].contains(field.label) {
                    Text("\(value.count) / 500")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(value.count > 500 ? Color.red : .muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func levelName(_ index: Int) -> String {
        let regions = ["省份", "城市", "区县", "乡镇或街道"]
        return field.label == "离校去向" && regions.indices
            .contains(index) ? regions[index] : "第\(index + 1)级"
    }

    private func pathBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: {
                let path = value.components(separatedBy: ",")
                return index < path.count ? path[index] : ""
            },
            set: { code in
                var path = Array(value.split(separator: ",").prefix(index).map(String.init))
                if !code.isEmpty { path.append(code) }
                value = path.joined(separator: ",")
            }
        )
    }

    private func dateInput(_ index: Int) -> some View {
        let format = field.dateFormatter
        let time = field.kind.contains("time")
        let date = field.kind.contains("date")
        let selection = Binding<Date>(
            get: {
                let parts = value.components(separatedBy: "~")
                let raw = parts.indices.contains(index) ? parts[index] : ""
                return format.date(from: raw) ?? format.date(from: raw + ":00") ?? .now
            },
            set: { input in
                var parts = value.components(separatedBy: "~")
                while parts.count <= index {
                    parts.append("")
                }
                let rounded = CampusCalendar.calendar
                    .dateInterval(of: .minute, for: input)?
                    .start ?? input
                parts[index] = format.string(from: rounded)
                value = parts.joined(separator: "~")
            }
        )
        return DatePicker(
            field.isRange ? (index == 0 ? "开始" : "结束") : (date ? "日期" : "时间"),
            selection: selection,
            displayedComponents: time ? (date ? [.date, .hourAndMinute] : .hourAndMinute) : .date
        )
        .datePickerStyle(.compact)
        .environment(\.timeZone, CampusCalendar.calendar.timeZone)
        .accessibilityIdentifier("date-\(field.id)-\(index)")
        .frame(minHeight: 44)
    }
}

#if DEBUG
    #Preview {
        @Previewable @State var value = ""
        Form { ApplicationInput(field: StudentField(["fieldName": "事由"]), value: $value) }
    }
#endif
