import SwiftUI

struct StudentPage: View {
    @State private var selection: StudentService?
    @Environment(AcademicStore.self) private var academic

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageTitle(title: "学工")
                VStack(spacing: 0) {
                    ServiceRow(
                        title: "请假", description: "提交与查看请假申请", symbol: "calendar.badge.clock",
                        color: .blue
                    ) {
                        selection = .leave
                    }
                    Divider().padding(.leading, 74)
                    ServiceRow(
                        title: "假期去向登记", description: "登记留校或离校去向", symbol: "suitcase.fill",
                        color: .mint
                    ) {
                        selection = .vacation
                    }
                    Divider().padding(.leading, 74)
                    ServiceRow(
                        title: "返校打卡",
                        description: "查看任务与打卡范围",
                        symbol: "location.fill",
                        color: .slate
                    ) {
                        selection = .checkIn
                    }
                }.campusCard()
                if !academic.isSignedIn { LoginInvitation() }
            }
            .padding(.horizontal, 19)
            .padding(.top, 15)
        }
        .background(Color.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $selection) { service in
            if service == .checkIn {
                CheckInPage().id(academic.username)
            } else {
                ApplicationList(service: service).id(academic.username)
            }
        }
    }
}

struct ApplicationList: View {
    let service: StudentService
    @Environment(AcademicStore.self) private var academic
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var snapshot: [StudentApplication]? {
        #if DEBUG
            if academic.isExample { return Examples.applications }
        #endif
        return academic.applications.list(service, owner: academic.username)
    }

    @State private var selection: StudentApplication?
    @State private var creating = false
    @State private var loading = false
    @State private var refreshAfterLoading = false
    @State private var issue: String?
    private var available: Bool { academic.isSignedIn }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if !academic.isSignedIn {
                    LoginInvitation()
                } else {
                    if academic
                        .isExample { Text("示例数据").font(.caption).foregroundStyle(Color.muted) }
                    if let issue { Notice(text: issue, symbol: "exclamationmark.triangle") }
                    if academic.applications.saveFailed {
                        Notice(text: "申请列表未能保存到本机。", symbol: "exclamationmark.triangle")
                    }
                    if snapshot?.isEmpty == true && issue == nil {
                        ContentUnavailableView(
                            "暂无申请", systemImage: "doc.text", description: Text("轻点右下角的加号创建申请")
                        )
                    }
                    ForEach(snapshot ?? []) { row in
                        Button {
                            selection = row
                        } label: {
                            ApplicationCard(service: service, row: row)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("application-" + row.id)
                        .transition(reduceMotion ? .identity : .opacity
                            .combined(with: .scale(scale: 0.97)))
                    }
                }
            }
            .padding(19)
            .padding(.bottom, 76)
        }
        .background(Color.canvas)
        .navigationTitle(service.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if loading {
                ToolbarItem(placement: .topBarTrailing) {
                    ProgressView().controlSize(.small).accessibilityLabel("正在更新申请列表")
                }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if available {
                Button {
                    creating = true
                } label: {
                    Image(systemName: "plus").font(.title2.bold()).frame(width: 46, height: 52)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .tint(.brand)
                .padding(20)
                .accessibilityLabel("新建申请")
            }
        }
        .campusFeedback(.selection, trigger: creating)
        .task(id: ObjectIdentifier(academic.student)) { await reload() }
        .refreshable { await reload() }
        .sheet(item: $selection) { row in
            NavigationStack {
                ApplicationSheet(service: service, row: row) {
                    await reload(afterCancellation: true)
                }
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $creating, onDismiss: { Task { await reload() } }) {
            NavigationStack { ApplicationSheet(service: service, row: nil) }
        }
    }

    private func reload(afterCancellation: Bool = false) async {
        guard available, !academic.isExample else { return }
        if loading {
            if afterCancellation { refreshAfterLoading = true }
            return
        }
        loading = true
        defer {
            loading = false
            if refreshAfterLoading {
                refreshAfterLoading = false
                Task { await reload(afterCancellation: true) }
            }
        }
        issue = nil
        do {
            let client = academic.student
            let credentials = try await academic.studentCredentials()
            let list = try await client.applications(credentials, service: service)
            try Task.checkCancellation()
            guard client === academic.student else { return }
            withAnimation(.campus(reduceMotion)) {
                academic.applications.replace(list, for: service, owner: credentials.username)
            }
            let other: StudentService = service == .leave ? .vacation : .leave
            if !list.contains(where: \.active) {
                // A failed check must not cancel a previous high-frequency window.
                guard let remaining = try? await client.applications(credentials, service: other)
                else { return }
                guard client === academic.student else { return }
                try Task.checkCancellation()
                academic.applications.replace(remaining, for: other, owner: credentials.username)
            }
        } catch {
            if !Task.isCancelled { issue = AcademicStore.explain(error) }
        }
    }
}

struct ApplicationCard: View {
    let service: StudentService
    let row: StudentApplication

    private var swatch: Swatch {
        switch row.status {
        case "finish": .mint
        case "underway": .blue
        case "back", "end": .pink
        case "wait", "partFinish": .amber
        default: .slate
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(service.title + "申请").font(.headline)
                Spacer()
                Text(row.statusTitle)
                    .font(.caption.bold())
                    .padding(.horizontal, 11)
                    .padding(
                        .vertical,
                        6
                    )
                    .foregroundStyle(swatch.ink)
                    .background(swatch.fill, in: Capsule())
            }
            Text("申请时间　" + row.created).monospacedDigit()
            if !row.ended.isEmpty {
                Text("办结时间　" + row.ended).monospacedDigit()
            } else if !row.stage.isEmpty {
                Text("当前环节　" + row.stage)
            }
        }
        .font(.subheadline)
        .foregroundStyle(Color.ink)
        .padding(18)
        .campusCard()
    }
}

#if DEBUG
    #Preview { NavigationStack { StudentPage() }.exampleEnvironment() }
    #Preview { NavigationStack { ApplicationList(service: .leave) }.exampleEnvironment() }
    #Preview {
        ApplicationCard(
            service: .leave,
            row: try! StudentApplication([
                "ID": "1", "FLOW_STATUS": "underway", "CREATE_TIME": "2026-09-01 08:00",
            ])
        ).padding()
    }
#endif
