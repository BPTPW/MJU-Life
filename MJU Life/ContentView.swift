import SwiftUI

struct ContentView: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(LifeStore.self) private var life
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.scenePhase) private var phase
    @AppStorage("appearance") private var appearance = 0
    @AppStorage("automaticRefresh") private var automatic = true
    @AppStorage("haptics") private var haptics = true

    private var nextChange: Date {
        let now = navigation.now
        let events = ActivityPlanner.events(
            schedule: academic.schedule,
            laundry: life.runs,
            now: now
        )
        return navigation.systemTime(for: ActivityPlanner.nextChange(events, after: now))
    }

    var body: some View {
        @Bindable var navigation = navigation
        @Bindable var life = life
        let deadline = nextChange
        TabView(selection: $navigation.tab) {
            Tab("活动", systemImage: "bolt.horizontal.circle.fill", value: MainTab.activity) {
                NavigationStack { ActivityPage() }
            }
            Tab("学习", systemImage: "calendar", value: MainTab.study) {
                NavigationStack { StudyPage() }
            }
            Tab("学工", systemImage: "person.text.rectangle.fill", value: MainTab.student) {
                NavigationStack { StudentPage() }
            }
            Tab("生活", systemImage: "square.grid.2x2.fill", value: MainTab.life) {
                NavigationStack { LifePage() }
            }
            Tab("设置", systemImage: "gearshape.fill", value: MainTab.settings) {
                NavigationStack { SettingsPage() }
            }
        }
        .tint(Color.cobalt)
        .modifier(LiveActivitySync())
        .sheet(item: $navigation.destination) { selection in
            NavigationStack {
                destination(selection)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("关闭", systemImage: "xmark") { navigation.destination = nil }
                                .disabled(academic
                                    .busy && (selection.id == "login" || selection.id == "term"))
                                .accessibilityIdentifier("dismissSheet")
                        }
                    }
            }
            .presentationDragIndicator(.visible)
            .presentationDetents(detents(selection))
            .alert(
                "计时提醒",
                isPresented: Binding(
                    get: { life.notice != nil },
                    set: { if !$0 { life.notice = nil } }
                )
            ) {
                Button("好") { life.notice = nil }
            } message: { Text(life.notice ?? "") }
        }
        .alert(
            "提示",
            isPresented: Binding(get: { life.notice != nil && navigation.destination == nil },
                                 set: { if !$0 { life.notice = nil } })
        ) {
            Button("好") { life.notice = nil }
        } message: { Text(life.notice ?? "") }
        .sensoryFeedback(.selection, trigger: navigation.tab) { _, _ in haptics }
        .sensoryFeedback(.impact(weight: .light), trigger: navigation.destination?.id) { _, next in
            haptics && next != nil
        }
        .sensoryFeedback(trigger: life.runs.count(where: { $0.machine?.hasPrefix("xiaoyi:") != true })) { old, new in
            guard haptics else { return nil }
            return new > old ? .success : .impact(weight: .medium)
        }
        .campusFeedback(.success, trigger: academic.updates.manualSuccess)
        .campusFeedback(.error, trigger: academic.updates.manualFailure)
        .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark : nil)
        .environment(\.locale, Locale(identifier: "zh_CN"))
        .environment(\.timeZone, CampusCalendar.calendar.timeZone)
        .task(id: "\(phase)-\(automatic)-\(academic.username ?? "")-\(life.power?.room.roomID ?? "")") {
            guard phase == .active else { return }
            life.removeExpired(now: navigation.refreshTime())
            await academic.updates.foreground(academic, life)
        }
        .onChange(of: phase, initial: true) { _, phase in
            if phase == .active { MorningGreeting.clearDelivered() }
        }
        .onChange(of: automatic) { rescheduleRefresh() }
        .onChange(of: academic.applications.hasActiveApplications) { rescheduleRefresh() }
        .task(id: deadline) {
            do { try await Task.sleep(for: .seconds(max(0.1, deadline.timeIntervalSinceNow))) }
            catch { return }
            guard !Task.isCancelled else { return }
            life.removeExpired(now: navigation.refreshTime())
        }
    }

    private func rescheduleRefresh() {
        Task { await academic.updates.schedule(academic, life) }
    }

    @ViewBuilder
    private func destination(_ selection: Destination) -> some View {
        switch selection {
        case .login: LoginView()
        case .term: TermView(term: academic.schedule?.term ?? .current(at: navigation.appTime()))
        case .timer: TimerView()
        case .power: PowerView()
        case .washer: WasherView()
        case .xiaoyi: AccountPage(water: false)
        case .water: AccountPage(water: true)
        case .parcel:
            #if DEBUG
            ParcelPage(store: life.ephemeral && academic.isExample ? .example() : ParcelStore(ephemeral: life.ephemeral))
            #else
            ParcelPage(store: ParcelStore())
            #endif
        case let .courses(courses): AcademicDetail(courses: courses)
        case let .exam(exam): AcademicDetail(exam: exam)
        case let .run(run): RunDetail(run: run)
        }
    }

    private func detents(_ selection: Destination) -> Set<PresentationDetent> {
        switch selection {
        case .run, .exam, .courses: [.medium, .large]
        default: [.large]
        }
    }
}

#if DEBUG
    #Preview("已同步") { ContentView().exampleEnvironment() }
    #Preview("未登录") { ContentView().exampleEnvironment(signedIn: false) }
#endif
