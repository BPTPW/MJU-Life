import SwiftUI

struct ChargerView: View {
    @Environment(LifeStore.self) private var life
    @State private var area = ""
    @State private var onlyFree = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 15) {
                if let snapshot = life.snapshot {
                    let date = snapshot.date
                    VStack(alignment: .leading, spacing: 10) {
                        Label("非实时快照", systemImage: "clock.arrow.circlepath").font(.headline)
                        Text("\(CampusCalendar.dayLabel(date, year: true)) \(CampusCalendar.clock(date))")
                            .font(.subheadline.monospacedDigit())
                        Text("来自第三方公开数据，可能已过期。空闲情况请以现场为准。")
                            .font(.footnote)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                        .padding(17).foregroundStyle(Swatch.amber.ink).campusCard(Swatch.amber.fill)
                    HStack {
                        Picker("片区", selection: $area) {
                            Text("全部片区").tag("")
                            ForEach(snapshot.areas, id: \.self) { Text($0).tag($0) }
                        }.pickerStyle(.menu).accessibilityLabel("充电片区")
                        Spacer()
                        Toggle("仅空闲", isOn: $onlyFree).fixedSize().font(.subheadline)
                    }
                    let devices = snapshot.devices.filter {
                        (area.isEmpty || $0.groupName == area) && (!onlyFree || $0.free > 0)
                    }
                    if devices.isEmpty { ContentUnavailableView("没有符合条件的充电桩", systemImage: "powerplug") }
                    ForEach(devices) { device in ChargerCard(device: device) }
                } else if life.chargerBusy {
                    ProgressView("正在读取快照…").frame(maxWidth: .infinity).padding(.top, 100)
                }
                if let error = life.chargerError {
                    Notice(text: error, symbol: "exclamationmark.triangle")
                    Button("重新加载") { Task { await life.loadChargers() } }.buttonStyle(.glass)
                }
            }.padding(18)
        }
        .background(Color.canvas)
        .navigationTitle("充电桩端口").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("刷新", systemImage: "arrow.clockwise") { Task { await life.loadChargers() } }
                    .disabled(life.chargerBusy)
            }
        }
        .refreshable { await life.loadChargers() }
        .task { if !life.chargerBusy { await life.loadChargers() } }
        .campusFeedback(.selection, trigger: area)
    }
}

struct ChargerCard: View {
    let device: ChargerSnapshot.Device

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(device.groupName).font(.headline)
                    Text(device.logicalCode).font(.caption.monospaced()).foregroundStyle(Color.muted)
                }
                Spacer()
                Text(device.online ? "\(device.free)/\(device.ports.count) 空闲" : "离线")
                    .foregroundStyle(device.free > 0 ? Swatch.mint.ink : Color.muted)
                    .font(.subheadline.bold())
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 6)], spacing: 7) {
                ForEach(device.ports) { port in
                    let idle = device.online && port.idle
                    let label = !device.online ? "离线" : idle ? "空闲" : port.status == "busy" ? "占用" : "未知"
                    VStack(spacing: 3) {
                        Text(port.portName ?? String(port.portNo)).font(.subheadline.bold())
                        Text(label).font(.caption2)
                    }.frame(maxWidth: .infinity).padding(.vertical, 6)
                        .foregroundStyle(idle ? Swatch.mint.ink : Swatch.slate.ink)
                        .background(idle ? Swatch.mint.fill : Swatch.slate.fill, in: .rect(cornerRadius: 9))
                        .accessibilityElement(children: .combine)
                }
            }
        }.padding(17).foregroundStyle(Color.ink).campusCard()
    }
}

#if DEBUG
#Preview("充电桩") { NavigationStack { ChargerView() }.exampleEnvironment() }
#Preview("端口") {
    ChargerCard(device: .init(logicalCode: "A001", groupName: "一区", online: true,
                             ports: (1...10).map { .init(portNo: $0, portName: nil, status: $0 == 7 ? "busy" : "idle") })).padding()
}
#endif
