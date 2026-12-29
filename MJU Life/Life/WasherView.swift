import SwiftUI

struct WasherView: View {
    @Environment(LifeStore.self) private var life
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @State private var serial = ""
    @State private var token = ""
    @State private var choose = false
    @State private var forget = false
    @State private var finished = 0
    @AppStorage("laundryNotifications") private var notify = false

    private var floor: String? {
        LaundryFloor.all.first { $0.machines.contains(serial) }?.name
    }

    var body: some View {
        Form {
            Section {
                Button { choose = true } label: {
                    LabeledContent("按楼层选择", value: floor ?? "设备目录")
                }
                TextField("设备编号", text: $serial)
                    .keyboardType(.numberPad)
                    .onChange(of: serial) { _, value in
                        serial = String(value.filter(\.isNumber).prefix(8))
                    }
            } header: { Text("乐爽设备") }
            Section {
                if life.hasToken {
                    LabeledContent("查询令牌", value: "已保存在钥匙串")
                    Button("移除令牌", role: .destructive) { forget = true }
                } else {
                    SecureField("本人 loginStatusId", text: $token)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            } footer: {
                Text("仅使用本人获授权的乐爽查询令牌。没有令牌时，可在生活页使用洗烘计时。")
            }
            Button {
                Task {
                    await life.loadWasher(serial: serial, token: token)
                    if life.hasToken { token = "" }
                    finished += 1
                }
            } label: {
                HStack {
                    if life.washerBusy { ProgressView() }
                    Text(life.washerBusy ? "查询中…" : "查询设备状态").bold()
                }.frame(maxWidth: .infinity)
            }.disabled(serial.count < 5 || (!life.hasToken && token.isEmpty))
            if let error = life
                .washerError { Notice(text: error, symbol: "exclamationmark.triangle") }
            if let status = life.status, status.serial == serial {
                Section("查询结果") {
                    LabeledContent(
                        status.name.isEmpty ? status.kind.rawValue + "机" : status.name,
                        value: status.status
                    )
                    if !status.address.isEmpty { LabeledContent("位置", value: status.address) }
                    LabeledContent("查询时间", value: CampusCalendar.clock(status.checkedAt))
                    if let end = status.estimatedEnd.map({ navigation.appTime(at: $0) }) {
                        LabeledContent("预计结束", value: CampusCalendar.clock(end))
                        Toggle("到点通知", isOn: $notify).disabled(navigation.isSimulatingTime)
                        Button("按剩余时间开始计时") { begin(status, end: end) }
                            .disabled(end <= navigation.now)
                    }
                }
            }
        }
        .disabled(life.washerBusy)
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .navigationTitle("乐爽设备")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if serial.isEmpty { serial = life.selectedMachine } }
        .sensoryFeedback(trigger: finished) { _, _ in
            guard UserDefaults.standard.object(forKey: "haptics") as? Bool ?? true
            else { return nil }
            return life.washerError == nil ? .success : .error
        }
        .sheet(isPresented: $choose) { NavigationStack { MachineDirectory(serial: $serial) } }
        .confirmationDialog("从本机移除乐爽查询令牌？", isPresented: $forget, titleVisibility: .visible) {
            Button("移除", role: .destructive) { Task { await life.forgetToken() } }
        }
    }

    private func begin(_ status: LaundryStatus, end: Date) {
        let now = navigation.refreshTime()
        guard end > now else { life.washerError = "预计时间已到，请重新查询。"; return }
        let name = status.address.isEmpty ? (floor ?? "设备 \(serial)") : status.address
        let run = LaundryRun(
            kind: status.kind,
            label: name,
            interval: DateInterval(start: now, end: end),
            machine: serial
        )
        guard life.start(run, now: now) else { return }
        navigation.tab = .activity
        dismiss()
        if notify && !navigation.isSimulatingTime { Task { await life.remind(run) } }
    }
}

struct MachineDirectory: View {
    @Binding var serial: String
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(LaundryFloor.all) { floor in
                let filtered = floor.machines
                    .filter { search.isEmpty || floor.name.contains(search) || $0.contains(search) }
                if !filtered.isEmpty {
                    Section(floor.name) {
                        ForEach(filtered, id: \.self) { id in
                            Button { serial = id; dismiss() } label: {
                                HStack {
                                    Label(
                                        id,
                                        systemImage: floor.name.contains("烘") ? "dryer" : "washer"
                                    )
                                    Spacer()
                                    if id == serial { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("设备目录")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $search, prompt: "楼层或设备编号")
        .toolbar { Button("取消") { dismiss() } }
    }
}

#if DEBUG
    #Preview("设备查询") { NavigationStack { WasherView() }.exampleEnvironment(signedIn: false) }
    #Preview("楼层选择") { NavigationStack { MachineDirectory(serial: .constant("801631")) } }
#endif
