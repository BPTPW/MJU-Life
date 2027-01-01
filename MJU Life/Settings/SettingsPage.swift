import ActivityKit
import SwiftUI

struct SettingsPage: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    @Environment(LifeStore.self) private var life
    @AppStorage("automaticRefresh") private var automatic = true
    @AppStorage("liveEnabled") private var live = true
    @AppStorage("liveSchedule") private var scheduleNext = false
    @AppStorage("haptics") private var haptics = true
    @AppStorage(MorningGreeting.enabledKey) private var morningGreeting = true
    @AppStorage("appearance") private var appearance = 0
    @State private var confirmLogout = false
    @State private var showLicense = false
    @State private var systemLiveEnabled = ActivityAuthorizationInfo().areActivitiesEnabled

    #if DEBUG
        @State private var greetingError: String?
        @AppStorage(CheckInTask.examplePhotoKey) private var checkInPhoto = false
    #endif

    var body: some View {
        List {
            Section {
                StudentHeader()
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            if academic.isSignedIn {
                Section("校园同步") {
                    if let schedule = academic.schedule {
                        let term = schedule.term
                        Button { navigation.destination = .term } label: {
                            LabeledContent("学期与周次") {
                                HStack(spacing: 6) {
                                    ViewThatFits(in: .horizontal) {
                                        Text(term.label).fixedSize(horizontal: true, vertical: false)
                                        Text("\(term.year)–\(term.year + 1) · \(term.semester.title)")
                                            .minimumScaleFactor(0.8)
                                            .accessibilityLabel(term.label)
                                    }
                                    .font(.footnote)
                                    .lineLimit(1)
                                    Image(systemName: "chevron.right")
                                        .font(.caption.bold())
                                        .fixedSize()
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                        .disabled(academic.isExample || academic.busy)
                        .foregroundStyle(Color.ink)
                    }
                    if !academic.isExample {
                        Toggle("自动同步", isOn: $automatic)
                        Button {
                            Task {
                                await academic.updates.refresh(academic, life, source: .settings)
                            }
                        } label: {
                            LabeledContent {
                                if academic.busy { ProgressView() }
                                else if let date = academic.schedule?.fetchedAt {
                                    Text(
                                        "\(CampusCalendar.shortDate(date)) \(CampusCalendar.clock(date))"
                                    )
                                    .monospacedDigit()
                                    .font(.footnote)
                                }
                            } label: { Label("立即同步", systemImage: "arrow.triangle.2.circlepath") }
                        }.disabled(academic.busy || academic.updates.running)
                        if let error = academic.updates.failure {
                            Notice(text: error, symbol: "exclamationmark.triangle")
                        }
                        if automatic {
                            Text(academic.applications.hasActiveApplications
                                 ? "申请进行中，每 20 分钟尝试更新学工消息和申请状态。教务和宿舍余电每小时尝试更新，后台执行时机由系统决定。"
                                 : "每小时尝试更新教务、学工和宿舍余电。后台执行时机由系统决定。")
                                .font(.footnote).foregroundStyle(Color.muted)
                        }
                    }
                    if let message = academic.message {
                        Notice(text: message, symbol: "exclamationmark.triangle")
                    }
                    if academic.needsLogin {
                        Button("重新登录") { navigation.destination = .login }
                    }
                }
            }
            Section {
                Toggle(isOn: $live) { Label("实时活动", systemImage: "livephoto") }
                if live {
                    Toggle("提前安排下一项", isOn: $scheduleNext)
                    if !systemLiveEnabled {
                        Link(
                            "在系统设置中允许实时活动",
                            destination: URL(string: UIApplication.openSettingsURLString)!
                        )
                    }
                    if let issue = navigation.liveIssue { Notice(text: issue) }
                }
            } header: { Text("锁屏与灵动岛") }
                footer: {
                    if live {
                        Text(scheduleNext
                            ? "在开始前 30 分钟显示一项，系统会在预定启动时提醒。考试优先，其次是课程和洗烘。"
                            : "使用 App 时，显示进行中或 30 分钟内开始的一项活动。考试优先，其次是课程和洗烘。")
                    }
                }
            Section("使用偏好") {
                Toggle(isOn: $morningGreeting) {
                    Label("每日问候", systemImage: "sunrise")
                }
                .onChange(of: morningGreeting) { _, enabled in
                    if !enabled {
                        MorningGreeting.cancel()
                    } else {
                        Task {
                            guard !academic.isExample, let schedule = academic.schedule else { return }
                            await MorningGreeting.update(schedule: schedule)
                        }
                    }
                }
                Picker(selection: $appearance) {
                    Text("跟随系统").tag(0)
                    Text("浅色").tag(1)
                    Text("深色").tag(2)
                } label: { Label("外观", systemImage: "circle.lefthalf.filled") }
                Toggle(isOn: $haptics) { Label("触感反馈", systemImage: "waveform") }
            }
            #if DEBUG
                Section("调试") {
                    Toggle("返校打卡-拍照", isOn: $checkInPhoto)
                        .accessibilityIdentifier("debugCheckInPhoto")
                    NavigationLink {
                        DebugTimeSettings(date: navigation.appTime())
                    } label: {
                        LabeledContent("模拟时间", value: navigation.isSimulatingTime ? "已启用" : "跟随系统")
                    }
                    .accessibilityIdentifier("debugTimeSettings")
                    Button("立即发送问候通知") {
                        let greeting = MorningGreeting(date: navigation.appTime(), schedule: academic.schedule)
                        Task { greetingError = await greeting.sendImmediately() }
                    }
                    .accessibilityIdentifier("debugMorningGreeting")
                    if let greetingError {
                        Notice(text: greetingError, symbol: "exclamationmark.triangle")
                    }
                    NavigationLink("课程配色预览") {
                        DebugCourseColors(schedule: academic.schedule)
                    }
                    .accessibilityIdentifier("debugCourseColors")
                    NavigationLink("刷新记录") {
                        RefreshHistoryPage(history: academic.updates.history)
                    }
                    .accessibilityIdentifier("refreshHistory")
                }
            #endif
            Section {
                LabeledContent(
                    "闽江生活",
                    value: Bundle.main
                        .infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                )
                Button("数据来源与开源许可") { showLicense = true }.foregroundStyle(Color.ink)
                #if DEBUG
                    if !academic.isSignedIn {
                        Button("体验示例数据") {
                            academic.showExample(Examples.schedule()); navigation.tab = .activity
                        }
                        .disabled(academic.busy)
                        .accessibilityIdentifier("showExample")
                    }
                #endif
            } footer: {
                Text("软件内容仅供参考，课程与考试安排请以学校教务系统为准。")
            }
            if academic.isSignedIn {
                Section {
                    Button(academic.isExample ? "退出示例" : "退出登录", role: .destructive) {
                        if academic.isExample { Task { await academic.logout() } }
                        else { confirmLogout = true }
                    }
                    .disabled(academic.busy)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .navigationTitle("设置")
        .onAppear { systemLiveEnabled = ActivityAuthorizationInfo().areActivitiesEnabled }
        .campusFeedback(.selection, trigger: appearance)
        .confirmationDialog(
            "退出后将清除本机保存的学号、密码、教务数据、学工消息与紧急联系人。独立的生活服务设置会保留。",
            isPresented: $confirmLogout,
            titleVisibility: .visible
        ) {
            Button("退出登录", role: .destructive) { Task { await academic.logout() } }
        }
        .sheet(isPresented: $showLicense) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("课表、考试和成绩来自学校教务系统，消息和申请来自学工系统。余电由微后勤提供，洗衣与直饮水数据由小依和亚都提供。")
                        Link(
                            "Mju-tool · 校园目录与快递服务",
                            destination: URL(string: "https://github.com/Yun1uo-07/Mju-tool")!
                        )
                        if let url = Bundle.main.url(
                            forResource: "CatalogLicense",
                            withExtension: "txt"
                        ),
                            let license = try? String(contentsOf: url, encoding: .utf8)
                        {
                            Text(verbatim: license).font(.footnote).foregroundStyle(Color.muted)
                        }
                    }.padding(22)
                }
                .navigationTitle("数据来源")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { showLicense = false } }
            }
        }
    }
}

struct StudentHeader: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation

    var body: some View {
        let profile = academic.schedule?.profile
        HStack(spacing: 15) {
            ZStack {
                Circle().fill(Swatch.blue.fill).frame(width: 62, height: 62)
                if let initial = profile?.name.first {
                    Text(String(initial)).font(.title.bold()).foregroundStyle(Swatch.blue.ink)
                } else {
                    Image(systemName: "person.fill").font(.title2).foregroundStyle(Swatch.blue.ink)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                if let username = academic.username {
                    Text(profile?.name.isEmpty == false ? profile!.name : "闽江大学学生")
                        .font(.title3.bold())
                    Text(verbatim: username)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Color.muted)
                    let line = [profile?.college, profile?.className ?? profile?.major]
                        .compactMap { $0 }
                        .filter { !$0.isEmpty }
                        .joined(separator: " · ")
                    if !line.isEmpty { Text(line).font(.footnote).foregroundStyle(Color.muted) }
                } else {
                    Text("登录校园账号").font(.headline)
                    Text("同步课表与考试").font(.subheadline).foregroundStyle(Color.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if !academic.isSignedIn {
                Button("登录") { navigation.destination = .login }
                    .buttonStyle(.glassProminent)
                    .tint(.brand)
                    .disabled(academic.busy)
                    .accessibilityIdentifier("loginSettings")
            }
        }
        .foregroundStyle(Color.ink)
        .padding(18)
        .campusCard()
    }
}

#if DEBUG
    private struct DebugTimeSettings: View {
        @Environment(CampusNavigation.self) private var navigation
        @Environment(LifeStore.self) private var life
        @State var date: Date

        var body: some View {
            Form {
                Section {
                    LabeledContent("时间来源", value: navigation.isSimulatingTime ? "模拟时间" : "系统时间")
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let now = navigation.appTime(at: context.date)
                        LabeledContent("App 当前时间",
                                       value: "\(CampusCalendar.dayLabel(now, year: true)) \(CampusCalendar.clock(now))")
                    }
                }
                Section {
                    DatePicker(
                        "日期与时间",
                        selection: $date,
                        displayedComponents: [.date, .hourAndMinute]
                    )
                    Button("应用模拟时间") {
                        let selected = CampusCalendar.calendar
                            .dateInterval(of: .minute, for: date)?
                            .start ?? date
                        life.beginTimeSimulation()
                        navigation.setSimulatedTime(selected)
                    }
                    .accessibilityIdentifier("applyDebugTime")
                    Button("恢复系统时间") {
                        navigation.restoreSystemTime()
                        life.endTimeSimulation(now: navigation.now)
                        date = navigation.now
                    }
                    .disabled(!navigation.isSimulatingTime)
                    .accessibilityIdentifier("restoreSystemTime")
                } footer: {
                    Text("模拟时间从选定的北京时间继续走，并用于锁屏和灵动岛的实时活动。模拟计时不会发送到点通知。重启 App 会恢复系统时间。")
                }
            }
            .navigationTitle("模拟时间")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    #Preview { NavigationStack { SettingsPage() }.exampleEnvironment() }
    #Preview("学生资料") { StudentHeader().exampleEnvironment().padding() }
#endif
