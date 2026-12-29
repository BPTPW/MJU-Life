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
            VStack(alignment: .leading) {
                Text(title)
                dateInput(0)
                if field.isRange { dateInput(1) }
            }
        } else {
            VStack(alignment: .leading) {
                Text(title)
                TextField("请输入", text: $value, axis: .vertical)
                    .keyboardType(field.emergency == "phone" ? .phonePad : .default)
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
        let current = index < parts.count ? format.date(from: parts[index]) : nil
        func assign(_ input: Date) {
            var result = value.components(separatedBy: "~")
            while result.count <= index { result.append("") }
            result[index] = format.string(from: input)
            value = result.joined(separator: "~")
        }
        let label = field.isRange ? (index == 0 ? "开始" : "结束") : "选择时间"
        return HStack {
            if let current {
                DatePicker(
                    label, selection: Binding(get: { current }, set: assign),
                    displayedComponents: time ? (date ? [.date, .hourAndMinute] : .hourAndMinute) : .date)
            } else {
                Button("选择" + (field.isRange ? label + "时间" : "日期")) { assign(.now) }.buttonStyle(.borderless)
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
