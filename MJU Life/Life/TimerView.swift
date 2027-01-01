import SwiftUI

struct TimerView: View {
    @Environment(LifeStore.self) private var life
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("laundryNotifications") private var notify = false
    @State private var kind: LaundryKind = .washer
    @State private var minutes = 40
    @State private var label = ""

    var body: some View {
        Form {
            Section {
                Picker("类型", selection: $kind) {
                    ForEach(LaundryKind.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .campusFeedback(.selection, trigger: kind)
                TextField("位置或设备名称（选填）", text: $label)
                    .onChange(of: label) { _, text in label = String(text.prefix(40)) }
            }
            Section {
                Stepper(value: $minutes, in: 1 ... 240) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "\(minutes)")
                            .font(.system(.largeTitle, design: .rounded, weight: .bold))
                            .monospacedDigit()
                            .contentTransition(.numericText(value: Double(minutes)))
                        Text("分钟").font(.headline)
                    }
                }.accessibilityIdentifier("timerMinutes")
                HStack {
                    ForEach([15, 30, 40, 60], id: \.self) { value in
                        Button { minutes = value } label: {
                            Text("\(value) 分")
                                .font(.subheadline.weight(.semibold))
                                .padding(.vertical, 10)
                                .frame(maxWidth: .infinity)
                                .foregroundStyle(minutes == value ? .white : Color.cobalt)
                                .background(
                                    minutes == value ? Color.brand : Swatch.blue.fill,
                                    in: Capsule()
                                )
                        }.buttonStyle(.plain)
                    }
                }
                Toggle("到点通知", isOn: $notify).disabled(navigation.isSimulatingTime)
            } footer: {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let date = navigation.appTime(at: context.date)
                        .addingTimeInterval(TimeInterval(minutes * 60))
                    Text("预计 \(CampusCalendar.clock(date)) 结束。仅在本机计时，不会启动设备或扣费。")
                }
            }
            Button(action: begin) {
                Label("开始计时", systemImage: "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(.brand)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .accessibilityIdentifier("startTimer")
        }
        .navigationTitle("洗烘计时")
        .navigationBarTitleDisplayMode(.inline)
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .campusFeedback(.selection, trigger: minutes)
        .animation(.campus(reduceMotion), value: minutes)
    }

    private func begin() {
        let now = navigation.refreshTime()
        let run = LaundryRun(
            kind: kind,
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            interval: DateInterval(start: now, duration: TimeInterval(minutes * 60))
        )
        guard life.start(run, now: now) else { return }
        navigation.tab = .activity
        dismiss()
        if notify, !navigation.isSimulatingTime { Task { await life.remind(run) } }
    }
}

struct RunDetail: View {
    let run: LaundryRun
    @Environment(LifeStore.self) private var life
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false

    var body: some View {
        VStack(spacing: 20) {
            IconTile(name: run.kind.symbol, swatch: .mint, size: 60)
            if let serial = run.machine,
               !serial
                   .hasPrefix("xiaoyi:")
            {
                Text("设备 \(serial)").font(.subheadline).foregroundStyle(Color.muted)
            }
            if !run.label.isEmpty { Text(run.label).font(.headline) }
            if let run = life.runs.first(where: { $0.id == self.run.id }),
               run.interval.end > navigation.now
            {
                CountdownText(to: run.interval.end).font(.system(
                    size: 46,
                    weight: .bold,
                    design: .rounded
                ))
                Text("预计 \(CampusCalendar.clock(run.interval.end)) 结束").foregroundStyle(Color.muted)
                Button("结束计时", role: .destructive) { confirming = true }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("stopTimer")
            } else { Text("计时已结束").font(.title2.bold()) }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .navigationTitle(run.kind.rawValue + "计时")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("仅结束本机计时，不会停止设备。", isPresented: $confirming,
                            titleVisibility: .visible)
        {
            Button("确认结束计时", role: .destructive) { life.stop(run); dismiss() }
        }
    }
}

#if DEBUG
    #Preview("新增计时") { NavigationStack { TimerView() }.exampleEnvironment() }
    #Preview("计时详情") { NavigationStack { RunDetail(run: Examples.run) }.exampleEnvironment() }
#endif
