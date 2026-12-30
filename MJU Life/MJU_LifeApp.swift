import SwiftUI
import BackgroundTasks
import UserNotifications

@main
struct MJU_LifeApp: App {
    @State private var academic: AcademicStore
    @State private var life: LifeStore
    @State private var navigation: CampusNavigation
    private let router: NotificationRouter

    init() {
        let navigation = CampusNavigation()
        _navigation = State(initialValue: navigation)
        router = NotificationRouter(navigation: navigation)
        UNUserNotificationCenter.current().delegate = router
        let academic = AcademicStore()
        #if DEBUG
            let demo = ProcessInfo.processInfo.arguments.contains("--mju-example")
            let testing = ProcessInfo.processInfo.arguments.contains("--ui-test")
            let life = LifeStore(ephemeral: demo || testing)
            if testing { academic.useGuestTestState() }
            if demo {
                academic.showExample(Examples.schedule())
                life.start(Examples.run)
            }
        #else
            let life = LifeStore()
        #endif
        life.inbox = academic.inbox
        _academic = State(initialValue: academic)
        _life = State(initialValue: life)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(academic)
                .environment(life)
                .environment(navigation)
        }
        .backgroundTask(.appRefresh(RefreshCoordinator.identifier)) { [academic, life] in
            guard await RefreshCoordinator.automatic else { return }
            await RefreshCoordinator.schedule(academic.inbox)
            await academic.updates.refresh(academic, life, source: .background)
        }
    }
}
