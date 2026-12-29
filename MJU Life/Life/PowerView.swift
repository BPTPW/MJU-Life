import Charts
import SwiftUI

struct PowerView: View {
    @Environment(LifeStore.self) private var life
    @State private var changing = false
    @State private var forget = false
    @State private var failures = 0
    @State private var success = 0

    var body: some View {
        Group {
            if let reading = life.power, !changing {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        PowerSummary(reading: reading)
                            .onTapGesture { changing = true }
                            .accessibilityAddTraits(.isButton)
                        HStack {
                            Button("更换房间") { changing = true }
                            Spacer()
                            Button {
                                Task { await query(reading.room) }
                            } label: {
                                if life.powerBusy { ProgressView() }
                                else { Label("刷新", systemImage: "arrow.clockwise") }
                            }.buttonStyle(.glass)
                        }.disabled(life.powerBusy)
                        if let message = life.powerError { Notice(
                            text: message,
                            symbol: "exclamationmark.triangle"
                        ) }
                        if !reading.historyAvailable {
                            Notice(text: "余电已更新，用电记录暂时不可用。")
                        } else if !reading.history.isEmpty {
                            PowerHistory(readings: reading.history)
                        } else { Notice(text: "近 30 天暂无用电记录。") }
                        Button("移除已保存的房间", role: .destructive) { forget = true }
                            .font(.subheadline)
                            .disabled(life.powerBusy)
                    }.padding(18)
                }.refreshable { await query(reading.room) }
            } else {
                DormSelector { room in Task { await query(room) } }
            }
        }
        .navigationTitle(changing || life.power == nil ? "选择宿舍" : "宿舍电量")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.canvas)
        .campusFeedback(.success, trigger: success)
        .campusFeedback(.error, trigger: failures)
        .confirmationDialog("移除已保存的房间和用电记录？", isPresented: $forget, titleVisibility: .visible) {
            Button("移除", role: .destructive) { life.forgetRoom() }
        }
    }

    private func query(_ room: DormRoom) async {
        if await life.loadPower(room) { changing = false; success += 1 }
        else { failures += 1 }
    }
}

struct DormSelector: View {
    @Environment(LifeStore.self) private var life
    let select: (DormRoom) -> Void
    @State private var areaID = ""
    @State private var buildingID = ""
    @State private var roomID = ""
    private var areas: [DirectoryEntry] { DormDirectory.shared.areas }
    private var area: DirectoryEntry? { areas.first { $0.id == areaID } }
    private var building: DirectoryEntry? { area?.children.first { $0.id == buildingID } }
    private var room: DirectoryEntry? { building?.children.first { $0.id == roomID } }

    var body: some View {
        Form {
            Section {
                Picker("宿舍区", selection: $areaID) {
                    Text("请选择").tag("")
                    ForEach(areas) { Text($0.name).tag($0.id) }
                }.onChange(of: areaID) { buildingID = ""; roomID = "" }
                Picker("楼栋", selection: $buildingID) {
                    Text("请选择").tag("")
                    ForEach(area?.children ?? []) { Text($0.name).tag($0.id) }
                }
                .disabled(area == nil)
                .onChange(of: buildingID) { roomID = "" }
                NavigationLink {
                    DirectorySearch(rooms: building?.children ?? [], selection: $roomID)
                } label: {
                    LabeledContent("房间", value: room?.name ?? "请选择")
                }.disabled(building == nil)
            } footer: {
                Text("按微后勤目录选择本人宿舍的电表。带“卫”的条目对应单独的卫生间电表。")
            }
            if let message = life.powerError { Notice(
                text: message,
                symbol: "exclamationmark.triangle"
            ) }
            Button {
                if let area, let building, let room { select(DormRoom(
                    area: area,
                    building: building,
                    room: room
                )) }
            } label: {
                HStack {
                    if life.powerBusy { ProgressView() }
                    Text(life.powerBusy ? "查询中…" : "查询并保存").bold()
                }.frame(maxWidth: .infinity)
            }.disabled(room == nil || life.powerBusy)
        }
        .disabled(life.powerBusy)
        .scrollContentBackground(.hidden)
        .campusFeedback(.selection, trigger: roomID)
    }
}

struct DirectorySearch: View {
    let rooms: [DirectoryEntry]
    @Binding var selection: String
    @State private var search = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(rooms.filter { search.isEmpty || $0.name.localizedStandardContains(search) }) { room in
            Button {
                selection = room.id
                dismiss()
            } label: {
                HStack {
                    Text(room.name).foregroundStyle(Color.ink)
                    Spacer()
                    if room.id == selection { Image(systemName: "checkmark") }
                }
            }
        }
        .searchable(text: $search, prompt: "输入房间号")
        .navigationTitle("选择房间")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct PowerHistory: View {
    let readings: [DailyElectricity]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("近 30 天用电").font(.headline)
            let total = readings.reduce(0) { $0 + $1.usage }
            Text(
                "共 \(readings.count) 条记录 · 合计 \(total, format: .number.precision(.fractionLength(2))) 度"
            )
            .font(.subheadline)
            .foregroundStyle(Color.muted)
            Chart(readings) { entry in
                BarMark(x: .value("日期", entry.date), y: .value("用电量（度）", entry.usage))
                    .foregroundStyle(Color.cobalt.gradient)
                    .cornerRadius(3)
            }
            .chartXAxis {
                AxisMarks(values: Array(stride(
                    from: 0,
                    to: readings.count,
                    by: max(1, readings.count / 4)
                )).map { readings[$0].date }) { value in
                    if let date = value.as(String.self) { AxisValueLabel(String(date.suffix(5))) }
                }
            }
            .frame(height: 166)
            DisclosureGroup("逐日明细") {
                ForEach(readings.reversed()) { entry in
                    LabeledContent(
                        entry.date,
                        value: "\(entry.usage.formatted(.number.precision(.fractionLength(2)))) 度"
                    )
                    .font(.subheadline.monospacedDigit())
                    .padding(.top, 10)
                }
            }
        }
        .foregroundStyle(Color.ink)
        .padding(18)
        .campusCard()
    }
}

#if DEBUG
    #Preview("电量") { NavigationStack { PowerView() }.exampleEnvironment() }
    #Preview("宿舍") { NavigationStack { DormSelector { _ in } }.exampleEnvironment() }
    #Preview("房间") {
        NavigationStack {
            DirectorySearch(rooms: DormDirectory.shared.areas.first?.children.first?.children ?? [],
                            selection: .constant(""))
        }
    }

    #Preview("用电趋势") {
        PowerHistory(readings: (1 ... 15)
            .map { DailyElectricity(date: "12-\($0)", usage: Double($0 % 7) + 0.2) }).padding()
    }
#endif
