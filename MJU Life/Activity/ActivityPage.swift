import SwiftUI

struct ActivityPage: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    @Environment(LifeStore.self) private var life
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var now: Date { navigation.now }
    private var today: [CampusEvent] {
        let events = ActivityPlanner.events(schedule: academic.schedule, laundry: life.runs, now: now)
        return ActivityPlanner.today(events, now: now)
    }

    var body: some View {
        let items = today
        let active = items.filter { $0.ongoing(now) }
        let next = items.filter { !$0.ongoing(now) }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    PageTitle(title: "活动", subtitle: "\(CampusCalendar.dayLabel(now)) · \(CampusCalendar.weekdayLabel(now))")
                    if let schedule = academic.schedule {
                        let week = schedule.term.week(of: now)
                        if week > 0 && schedule.weekRange.contains(week) {
                            Text("第 \(week) 周").font(.subheadline.bold())
                                .foregroundStyle(Swatch.blue.ink)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(Swatch.blue.fill, in: Capsule())
                        }
                    }
                }
                if !active.isEmpty { cards(active) }
                if !next.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("今天稍后").font(.title3.bold())
                        cards(next)
                    }
                }
                if !academic.isSignedIn {
                    LoginInvitation()
                } else if items.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        Image("CampusRiver").resizable().scaledToFit().accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("今天没有待办活动").font(.title3.bold())
                            Button { navigation.tab = .study } label: {
                                Label("查看学习安排", systemImage: "calendar").font(.subheadline.weight(.medium))
                            }.foregroundStyle(Color.cobalt)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
                    }.background(Color.paper).clipShape(.rect(cornerRadius: 23))
                }
                if let message = academic.message, academic.isSignedIn {
                    Button { navigation.tab = .settings } label: {
                        Notice(text: message + (academic.schedule == nil ? "" : " 当前显示上次同步的安排。"),
                               symbol: "exclamationmark.triangle.fill")
                    }
                }
                if items.isEmpty || !academic.isSignedIn {
                    ActivityShortcuts()
                }
            }
            .padding(.horizontal, 19).padding(.top, 15).padding(.bottom, 32)
            .animation(.campus(reduceMotion), value: items.map(\.id))
            .animation(.campus(reduceMotion), value: active.map(\.id))
        }
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .refreshable {
            navigation.refreshTime()
            if !academic.needsLogin { await academic.refresh() }
        }
        .toolbar(.hidden, for: .navigationBar)
    }

    private func cards(_ events: [CampusEvent]) -> some View {
        VStack(spacing: 14) {
            ForEach(events) {
                EventCard(event: $0, now: now)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.96).combined(with: .opacity))
            }
        }
    }
}

struct LoginInvitation: View {
    @Environment(CampusNavigation.self) private var navigation
    @Environment(AcademicStore.self) private var academic

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("CampusRiver").resizable().scaledToFit().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text("同步校园日程").font(.title2.bold()).foregroundStyle(Color.ink)
                Text("用学校统一身份认证登录，查看今天的课程、考试和倒计时。")
                    .font(.subheadline).foregroundStyle(Color.muted).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Button { navigation.destination = .login } label: {
                    Label("登录校园账号", systemImage: "person.crop.circle")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 38)
                }
                .tint(.brand).buttonStyle(.glassProminent).padding(.top, 8).disabled(academic.busy)
                .accessibilityIdentifier("loginInvitation")
            }.padding(20)
        }
        .clipShape(.rect(cornerRadius: 24)).campusCard(radius: 24)
    }
}

struct ActivityShortcuts: View {
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("常用工具").font(.title3.bold())
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                shortcut("洗烘计时", "timer", .mint, .timer)
                shortcut("宿舍电量", "bolt.fill", .amber, .power)
            }
        }
    }

    private func shortcut(_ title: String, _ symbol: String, _ color: Swatch, _ destination: Destination) -> some View {
        Button { navigation.destination = destination } label: {
            HStack(spacing: 9) {
                IconTile(name: symbol, swatch: color, size: 36)
                Text(title).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(13).campusCard(radius: 18)
        }.buttonStyle(.plain)
    }
}

#if DEBUG
#Preview("活动") { NavigationStack { ActivityPage() }.exampleEnvironment() }
#Preview("登录入口") { LoginInvitation().padding().exampleEnvironment(signedIn: false) }
#Preview("常用工具") { ActivityShortcuts().padding().exampleEnvironment() }
#endif
