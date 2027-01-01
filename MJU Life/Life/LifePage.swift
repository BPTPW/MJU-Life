import SwiftUI

struct LifePage: View {
    @Environment(LifeStore.self) private var life
    @Environment(CampusNavigation.self) private var navigation
    @State private var showParcels = false
    #if DEBUG
        @Environment(AcademicStore.self) private var academic
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageTitle(title: "生活")
                Button { navigation.destination = .power } label: {
                    PowerSummary(reading: life.power)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("powerEntry")
                VStack(alignment: .leading, spacing: 12) {
                    VStack(spacing: 0) {
                        ServiceRow(
                            title: "洗烘计时",
                            description: "手动计时",
                            symbol: "timer",
                            color: .mint
                        ) {
                            navigation.destination = .timer
                        }
                        Divider().padding(.leading, 74)
                        ServiceRow(title: "小依洗衣机", description: "账户余额、洗衣记录与剩余时间",
                                   symbol: "washer.fill", color: .blue)
                        {
                            navigation.destination = .xiaoyi
                        }
                        Divider().padding(.leading, 74)
                        ServiceRow(title: "亚都直饮水", description: "钱包余额与最近流水",
                                   symbol: "drop.fill", color: .blue)
                        {
                            navigation.destination = .water
                        }
                        Divider().padding(.leading, 74)
                        ServiceRow(title: "快递取件", description: "取件码、身份码与账号绑定",
                                   symbol: "shippingbox.fill", color: .purple)
                        { showParcels = true
                        }
                    }.campusCard()
                    ForEach(life.runs.filter { $0.interval.end > navigation.now }) { run in
                        Button { navigation.destination = .run(run) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: run.kind.symbol)
                                Text(run.label.isEmpty ? run.kind.rawValue : run.label).lineLimit(1)
                                Spacer()
                                CountdownText(to: run.interval.end)
                                    .font(.headline.monospacedDigit())
                            }
                            .padding(16)
                            .foregroundStyle(Swatch.mint.ink)
                            .background(Swatch.mint.fill, in: .rect(cornerRadius: 18))
                        }.buttonStyle(.plain)
                    }
                }
                if let error = life.powerError { Notice(
                    text: error,
                    symbol: "exclamationmark.triangle"
                ) }
            }
            .padding(.horizontal, 19)
            .padding(.top, 15)
            .padding(.bottom, 32)
        }
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showParcels) {
            #if DEBUG
                ParcelPage(store: academic
                    .isExample ? .example() : ParcelStore(ephemeral: life.ephemeral))
            #else
                ParcelPage(store: ParcelStore())
            #endif
        }
        .refreshable {
            if let room = life.power?.room { await life.loadPower(room) }
        }
    }
}

struct PowerSummary: View {
    let reading: PowerReading?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Label("宿舍电量", systemImage: "bolt.fill").font(.headline)
                Spacer()
                if let reading {
                    Text(reading.room.name).font(.subheadline).lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.caption.bold())
            }
            if let reading {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(reading.remaining, format: .number.precision(.fractionLength(2)))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: reading.remaining))
                        .animation(.campus(reduceMotion), value: reading.remaining)
                    Text("度").font(.subheadline.bold())
                    Spacer()
                    Text(
                        "\(CampusCalendar.shortDate(reading.date)) \(CampusCalendar.clock(reading.date)) 更新"
                    )
                    .font(.caption)
                }
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text("选择宿舍").font(.title2.bold())
                    Text("查询剩余电量和近 30 天用电记录").font(.subheadline)
                }
            }
        }
        .padding(20)
        .foregroundStyle(Swatch.amber.ink)
        .campusCard(Swatch.amber.fill)
    }
}

struct ServiceRow: View {
    let title: String
    let description: String
    let symbol: String
    let color: Swatch
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 13) {
                IconTile(name: symbol, swatch: color)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline)
                    Text(description).font(.footnote).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Color.muted)
            }
            .padding(16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("service-\(title)")
    }
}

#if DEBUG
    #Preview("生活") { NavigationStack { LifePage() }.exampleEnvironment() }
    #Preview("电量概览") { PowerSummary(reading: nil).padding() }
    #Preview("服务") {
        ServiceRow(title: "乐爽设备", description: "按楼层查询", symbol: "washer", color: .mint) {}
    }
#endif
