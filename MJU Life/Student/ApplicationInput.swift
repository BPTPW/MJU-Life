import SwiftUI

struct ApplicationInput: View {
    let field: StudentField
    @Binding var value: String
    private var title: String { field.label + (field.required ? " *" : "") }

    var body: some View {
        if field.kind == "checkbox" {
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
                            }))
                }
            }
        } else if !field.choices.isEmpty {
            Picker(title, selection: $value) {
                Text("请选择").tag("")
                ForEach(field.choices) { Text($0.label).tag($0.id) }
            }
        } else if field.kind.contains("date") || field.kind.contains("time") {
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
                    Text("\(value.count) / 500").font(.caption.monospacedDigit())
                        .foregroundStyle(value.count > 500 ? Color.red : .muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func dateInput(_ index: Int) -> some View {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = CampusCalendar.calendar.timeZone
        let time = field.kind.contains("time")
        let date = field.kind.contains("date")
        format.dateFormat = time ? (date ? "yyyy-MM-dd HH:mm:ss" : "HH:mm:ss") : "yyyy-MM-dd"
        let parts = value.components(separatedBy: "~")
        let current =
            index < parts.count
            ? format.date(from: parts[index]) ?? format.date(from: parts[index] + ":00") : nil
        func assign(_ input: Date) {
            var result = value.components(separatedBy: "~")
            while result.count <= index { result.append("") }
            let rounded = CampusCalendar.calendar.dateInterval(of: .minute, for: input)?.start ?? input
            result[index] = format.string(from: rounded)
            value = result.joined(separator: "~")
        }
        let label = field.isRange ? (index == 0 ? "开始" : "结束") : "选择时间"
        return HStack {
            if let current {
                DatePicker(
                    label, selection: Binding(get: { current }, set: assign),
                    displayedComponents: time ? (date ? [.date, .hourAndMinute] : .hourAndMinute) : .date)
            } else {
                Text(label)
                Spacer()
                Button("选择时间") { assign(.now) }.buttonStyle(.borderless)
                    .accessibilityLabel(field.isRange ? "选择" + label + "时间" : "选择时间")
                    .frame(minHeight: 44)
            }
        }
    }
}

#if DEBUG
    #Preview {
        @Previewable @State var value = ""
        Form { ApplicationInput(field: StudentField(["fieldName": "事由"]), value: $value) }
    }
#endif
