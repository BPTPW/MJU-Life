import SwiftUI
import WebKit

struct ApplicationSheet: View {
    let service: StudentService
    let row: StudentApplication?
    @Environment(AcademicStore.self) private var academic
    @Environment(\.dismiss) private var dismiss
    @State private var form: StudentForm?
    @State private var values: [String: String] = [:]
    @State private var busy = false
    @State private var issue: String?
    @State private var confirming = false
    @State private var official = false
    @State private var submitted = false

    var body: some View {
        content
        .disabled(busy)
        .scrollContentBackground(.hidden).background(Color.canvas)
        .navigationTitle(row == nil ? "新建" + service.title : "申请详情")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(busy || (row == nil && confirming))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("关闭", systemImage: "xmark") { dismiss() }.disabled(busy) }
            if row == nil, let form, form.supported, !submitted {
                ToolbarItem(placement: .confirmationAction) {
                    Button("提交") {
                        do { _ = try form.payload(values); confirming = true }
                        catch { issue = AcademicStore.explain(error) }
                    }.disabled(busy)
                }
            }
        }
        .confirmationDialog("确认向学工系统提交这份申请？", isPresented: $confirming, titleVisibility: .visible) {
            Button("确认提交") { Task { await submit() } }
        }
        .task { await load() }
        .sheet(isPresented: $official) {
            NavigationStack {
                OfficialForm(service: service, client: academic.student, row: row)
                    .navigationTitle("学工系统").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("完成") { official = false; dismiss() } }
            }
        }
    }

    private var content: some View {
        Form {
            if let row {
                Section("办理进度") {
                    LabeledContent("状态", value: row.statusTitle)
                    LabeledContent("申请时间", value: row.created)
                    if !row.stage.isEmpty { LabeledContent("当前环节", value: row.stage) }
                    if !row.ended.isEmpty { LabeledContent("办结时间", value: row.ended) }
                }
            }
            if let issue { Text(issue).foregroundStyle(.red) }
            if busy { ProgressView() }
            if let form {
                if row == nil && !form.supported {
                    Text("本次登记包含学校专用控件或联动规则，请在学校表单中填写。")
                } else {
                    Section(row == nil ? "填写申请" : "申请详情") {
                        ForEach(form.fields) { field in
                            if field.id == "qjsqBeforeTip" && !field.display.isEmpty {
                                Text(field.display).font(.subheadline)
                            } else if !field.hidden {
                                if row == nil && field.editable {
                                    ApplicationInput(field: field, value: input(field))
                                } else if !field.display.isEmpty {
                                    LabeledContent(field.label, value: field.display).textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
            if !busy && !submitted && (issue != nil || (row == nil && form?.supported == false)) {
                Button("打开学校原表单") { official = true }
            }
        }
    }

    private func input(_ field: StudentField) -> Binding<String> {
        Binding(get: { values[field.id] ?? field.value }, set: { values[field.id] = $0 })
    }

    private func load() async {
        busy = true
        defer { busy = false }
        do {
            let credentials = try await academic.studentCredentials()
            let result = try await academic.student.applicationForm(credentials, service: service, row: row)
            form = result
            if service == .vacation, row == nil, let data = try? await KeychainStore.shared.data(for: .emergency),
               let last = try? JSONDecoder().decode([String:String].self, from: data), last["owner"] == credentials.username {
                for field in result.fields where field.editable {
                    if let key = field.emergency { values[field.id] = last[key] }
                }
            }
        } catch { issue = AcademicStore.explain(error) }
    }

    private func submit() async {
        guard let form, !busy, !submitted else { return }
        busy = true
        defer { busy = false }
        do {
            let credentials = try await academic.studentCredentials()
            try await academic.student.submitApplication(credentials, form: form, values: values)
            submitted = true
            if service == .vacation {
                var contact = ["owner": credentials.username]
                for field in form.fields where field.editable {
                    if let key = field.emergency { contact[key] = values[field.id] ?? field.value }
                }
                if contact.count > 1 { try await KeychainStore.shared.save(JSONEncoder().encode(contact), for: .emergency) }
            }
            dismiss()
        } catch {
            issue = submitted ? "申请已提交，但未能保存紧急联系人。" : AcademicStore.explain(error) + " 若网络中断，请先检查申请列表，避免重复提交。"
        }
    }
}

struct ApplicationInput: View {
    let field: StudentField
    @Binding var value: String
    private var title: String { field.label + (field.required ? " *" : "") }

    var body: some View {
        if field.kind == "checkbox" {
            VStack(alignment: .leading) {
                Text(title)
                ForEach(field.choices) { choice in
                    Toggle(choice.label, isOn: Binding(get: { value.components(separatedBy: ",").contains(choice.id) }, set: { on in
                        var keys = value.components(separatedBy: ",").filter { !$0.isEmpty && $0 != choice.id }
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
                DatePicker(label, selection: Binding(get: { current }, set: assign),
                           displayedComponents: time ? (date ? [.date, .hourAndMinute] : .hourAndMinute) : .date)
            } else {
                Button("选择" + (field.isRange ? label + "时间" : "日期")) { assign(.now) }.buttonStyle(.borderless)
            }
        }
    }
}

struct OfficialForm: UIViewRepresentable {
    let service: StudentService
    let client: AcademicClient
    let row: StudentApplication?

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: .zero, configuration: config)
        Task {
            for cookie in await client.studentCookies() where cookie.domain == "xgxt.mju.edu.cn" {
                await config.websiteDataStore.httpCookieStore.setCookie(cookie)
            }
            var url = service.applicationURL
            if let row {
                let code = service.rawValue
                let root = CampusHTTP.student.deletingLastPathComponent()
                url = CampusHTTP.url(root.appending(path: "apply-detail/\(code)/\(code)/result/\(row.instance)"),
                                     query: [("id", row.id), ("sceneCode", "xssqck")])
            }
            view.load(URLRequest(url: url))
        }
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}
}

#if DEBUG
#Preview { NavigationStack { ApplicationSheet(service: .leave, row: nil) }.exampleEnvironment() }
#Preview {
    @Previewable @State var value = ""
    Form { ApplicationInput(field: StudentField(["fieldName":"事由"]), value: $value) }
}
#Preview { OfficialForm(service: .leave, client: AcademicClient(portal: .student), row: nil) }
#endif
