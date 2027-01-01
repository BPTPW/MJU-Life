import SwiftUI

struct ActivityPage: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    @Environment(LifeStore.self) private var life
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var now: Date { navigation.now }
    private var today: [CampusEvent] {
        let events = ActivityPlanner.events(
            schedule: academic.schedule,
            laundry: life.runs,
            now: now
        )
        return ActivityPlanner.today(events, now: now)
    }

    var body: some View {
        @Bindable var navigation = navigation
        let items = today
        let active = items.filter { $0.ongoing(now) }
        let next = items.filter { !$0.ongoing(now) }
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .center) {
                    PageTitle(
                        title: "活动",
                        subtitle: "\(CampusCalendar.dayLabel(now)) · \(CampusCalendar.weekdayLabel(now))"
                    )
                    if let schedule = academic.schedule {
                        let week = schedule.term.week(of: now)
                        if week > 0 && schedule.weekRange.contains(week) {
                            Text("第 \(week) 周")
                                .font(.subheadline.bold())
                                .foregroundStyle(Swatch.blue.ink)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(Swatch.blue.fill, in: Capsule())
                        }
                    }
                    Button { navigation.messages = true } label: {
                        Image(systemName: "bell.fill").frame(width: 30, height: 36)
                    }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
                    .accessibilityLabel("消息")
                    .accessibilityIdentifier("openMessages")
                }
                if academic.inbox.unread > 0 {
                    Button { navigation.messages = true } label: {
                        HStack(spacing: 10) {
                            Circle().fill(.red).frame(width: 9, height: 9)
                            Text("你有 \(academic.inbox.unread) 条未读消息")
                                .font(.subheadline.bold())
                                .contentTransition(.numericText())
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }
                        .padding(16)
                        .foregroundStyle(Swatch.blue.ink)
                        .campusCard(
                            Swatch.blue.fill,
                            radius: 17
                        )
                    }.buttonStyle(.plain)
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
                                Label("查看学习安排", systemImage: "calendar")
                                    .font(.subheadline.weight(.medium))
                            }.foregroundStyle(Color.cobalt)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                    }
                    .background(Color.paper)
                    .clipShape(.rect(cornerRadius: 23))
                }
                if let message = academic.message, academic.isSignedIn {
                    Button { navigation.tab = .settings } label: {
                        Notice(text: message + (academic.schedule == nil ? "" : " 当前显示上次同步的安排。"),
                               symbol: "exclamationmark.triangle.fill")
                    }
                }
            }
            .padding(.horizontal, 19)
            .padding(.top, 15)
            .padding(.bottom, 32)
            .animation(.campus(reduceMotion), value: items.map(\.id))
            .animation(.campus(reduceMotion), value: active.map(\.id))
        }
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .refreshable {
            navigation.refreshTime()
            await academic.updates.refresh(academic, life, source: .activity)
        }
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $navigation.messages) { MessageList() }
    }

    private func cards(_ events: [CampusEvent]) -> some View {
        VStack(spacing: 14) {
            ForEach(events) {
                EventCard(event: $0, now: now)
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.96)
                        .combined(with: .opacity))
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
                    .font(.subheadline)
                    .foregroundStyle(Color.muted)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Button { navigation.destination = .login } label: {
                    Label("登录校园账号", systemImage: "person.crop.circle")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 38)
                }
                .tint(.brand)
                .buttonStyle(.glassProminent)
                .padding(.top, 8)
                .disabled(academic.busy)
                .accessibilityIdentifier("loginInvitation")
            }.padding(20)
        }
        .clipShape(.rect(cornerRadius: 24))
        .campusCard(radius: 24)
    }
}

#if DEBUG
    #Preview("活动") { NavigationStack { ActivityPage() }.exampleEnvironment() }
    #Preview("登录入口") { LoginInvitation().padding().exampleEnvironment(signedIn: false) }
#endif
