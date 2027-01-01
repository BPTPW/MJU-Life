import SwiftUI

struct ApplicationSheet: View {
    let service: StudentService
    let row: StudentApplication?
    var refreshApplications: () async -> Void = {}
    @Environment(AcademicStore.self) private var academic
    @Environment(\.dismiss) private var dismiss
    @State private var form: StudentForm?
    @State private var values: [String: String] = [:]
    @State private var busy = false
    @State private var issue: String?
    @State private var cancellationIssue: String?
    @State private var confirming = false
    @State private var confirmingCancellation = false
    @State private var official = false
    @State private var submitted = false
    @State private var savedContact: [String: String] = [:]
    @State private var previousIDs: Set<String>?

    var body: some View {
        content
            .disabled(busy)
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
            .navigationTitle(row == nil ? "新建" + service.title : "申请详情")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(busy || confirming || confirmingCancellation)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                        .disabled(busy)
                        .accessibilityIdentifier(
                            "dismissApplication"
                        )
                }
                if busy {
                    ToolbarItem(placement: .topBarTrailing) {
                        ProgressView().controlSize(.small).accessibilityLabel("正在处理申请")
                    }
                } else if row == nil, let form, !form.requiresSchoolForm(values), !submitted,
                          !academic.isExample
                {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("提交") {
                            do {
                                _ = try form.payload(values)
                                confirming = true
                            } catch { issue = AcademicStore.explain(error) }
                        }
                        .confirmationDialog(
                            "确认向学工系统提交这份申请？", isPresented: $confirming, titleVisibility: .visible
                        ) {
                            Button("确认提交") { Task { await submit() } }
                        }
                    }
                }
            }
            .task { await load() }
            .sheet(isPresented: $official) {
                NavigationStack {
                    OfficialForm(
                        service: service,
                        client: academic.student,
                        row: row,
                        contact: savedContact
                    )
                    .navigationTitle("学工系统")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        Button("完成") {
                            official = false
                            Task { await finishOfficial() }
                        }
                    }
                }
            }
    }

    private var content: some View {
        Form {
            if academic.isExample { Text("示例模式，不会修改学工系统中的申请。") }
            if let row {
                Section("办理进度") {
                    LabeledContent("状态", value: row.statusTitle)
                    LabeledContent("申请时间", value: row.created)
                    if !row.stage.isEmpty { LabeledContent("当前环节", value: row.stage) }
                    if !row.ended.isEmpty { LabeledContent("办结时间", value: row.ended) }
                }
            }
            if let issue { Text(issue).foregroundStyle(.red) }
            if let form {
                if row == nil && !form.supported {
                    Text("本次登记包含学校专用控件或联动规则，请在学校表单中填写。")
                } else {
                    Section(row == nil ? "填写申请" : "申请详情") {
                        ForEach(form.fields) { field in
                            if field.id == "qjsqBeforeTip" && !field.display.isEmpty {
                                Text(field.display).font(.subheadline)
                            } else if (row == nil ? form.visible(field, values: values) : !field
                                .hidden)
                                && field.label != "身份证号"
                            {
                                if row == nil && field.optionalUpload {
                                    Button("如需上传附件，请改用学校表单") { openOfficial() }
                                } else if row == nil && field.canInput {
                                    ApplicationInput(field: field, value: input(field))
                                } else if !field.display.isEmpty {
                                    LabeledContent(field.label, value: field.display)
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }
            }
            if row == nil, let form, form.supported, form.requiresSchoolForm(values) {
                Text("学校未返回完整的离校选项，请重新打开申请或使用学校表单。").font(.footnote)
            }
            if !busy && !submitted
                && (issue != nil || (row == nil && form?.requiresSchoolForm(values) == true))
            {
                Button("打开学校原表单") { openOfficial() }
            }
            if service == .leave, let row, row.active {
                Section {
                    if let cancellationIssue { Text(cancellationIssue).foregroundStyle(.red) }
                    Button("取消申请", role: .destructive) { confirmingCancellation = true }
                        .alert("取消这份请假申请？", isPresented: $confirmingCancellation) {
                            Button("保留申请", role: .cancel) {}
                            Button("确认取消", role: .destructive) {
                                Task { await cancelLeave(row) }
                            }
                        }
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
    }

    private func input(_ field: StudentField) -> Binding<String> {
        Binding(get: { values[field.id] ?? field.value }, set: { values[field.id] = $0 })
    }

    private func load() async {
        guard form == nil else { return }
        defer {
            if row == nil, let form {
                let now = Date.now
                for field in form.fields where field.canInput && field.isDate {
                    values[field.id] = field.defaultDateValue(now: now)
                }
            }
        }
        #if DEBUG
            if academic.isExample {
                form = Examples.application(service, detail: row != nil)
                return
            }
        #endif
        busy = true
        defer { busy = false }
        do {
            let credentials = try await academic.studentCredentials()
            if service == .vacation, row == nil,
               let data = try? await KeychainStore.shared.data(for: .emergency),
               let last = try? JSONDecoder().decode([String: String].self, from: data),
               last["owner"] == credentials.username
            {
                savedContact = last.filter { ["name", "phone"].contains($0.key) }
            }
            let result = try await academic.student.applicationForm(
                credentials,
                service: service,
                row: row
            )
            form = result
            for field in result.fields where field.editable {
                if let key = field.emergency { values[field.id] = savedContact[key] }
            }
        } catch { issue = AcademicStore.explain(error) }
    }

    private func openOfficial() {
        Task {
            busy = true
            if service == .vacation, row == nil,
               let credentials = try? await academic.studentCredentials(),
               let list = try? await academic.student.applications(credentials, service: service)
            {
                previousIDs = Set(list.map(\.id))
            }
            busy = false
            if service == .vacation, let form {
                for field in form.fields {
                    if let key = field.emergency,
                       let value = values[field.id] { savedContact[key] = value }
                }
            }
            official = true
        }
    }

    // Only remember values from a newly confirmed server record, never an abandoned draft.
    private func finishOfficial() async {
        busy = true
        defer { dismiss() }
        guard service == .vacation, row == nil, let previousIDs,
              let credentials = try? await academic.studentCredentials(),
              let list = try? await academic.student.applications(credentials, service: service),
              let latest = list.first(where: { !previousIDs.contains($0.id) && $0.status != "cg" }),
              let details = try? await academic.student.applicationForm(
                  credentials, service: service, row: latest
              )
        else { return }
        var contact = ["owner": credentials.username]
        for field in details.fields {
            if let key = field.emergency, !field.value.isEmpty { contact[key] = field.value }
        }
        if contact.count > 1 {
            try? await KeychainStore.shared.save(JSONEncoder().encode(contact), for: .emergency)
        }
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
                if contact.count > 1 {
                    try await KeychainStore.shared.save(
                        JSONEncoder().encode(contact),
                        for: .emergency
                    )
                }
            }
            dismiss()
        } catch {
            issue = submitted ? "申请已提交，但未能保存紧急联系人。" : AcademicStore
                .explain(error) + " 若网络中断，请先检查申请列表，避免重复提交。"
        }
    }

    private func cancelLeave(_ row: StudentApplication) async {
        guard !busy else { return }
        #if DEBUG
            if academic.isExample {
                dismiss()
                return
            }
        #endif
        busy = true
        cancellationIssue = nil
        defer { busy = false }
        do {
            let credentials = try await academic.studentCredentials()
            try await academic.student.cancelLeaveApplication(credentials, id: row.id)
            await refreshApplications()
            dismiss()
        } catch {
            cancellationIssue = AcademicStore.explain(error)
        }
    }
}

#if DEBUG
    #Preview { NavigationStack { ApplicationSheet(service: .leave, row: nil) }.exampleEnvironment()
    }

    #Preview("进行中的请假") {
        NavigationStack {
            ApplicationSheet(service: .leave, row: Examples.applications.first)
        }.exampleEnvironment()
    }
#endif
