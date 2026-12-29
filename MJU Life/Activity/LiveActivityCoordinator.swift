import ActivityKit
import SwiftUI

nonisolated struct LivePlan: Equatable, Sendable {
    typealias State = CampusActivityAttributes.ContentState
    private(set) var state: State
    private(set) var scheduled: Date?
    private(set) var stale: Date

    static func make(events: [CampusEvent], now: Date, allowScheduling: Bool) -> LivePlan? {
        if let selected = ActivityPlanner.live(events, now: now) {
            return LivePlan(event: selected, now: now)
        }
        guard allowScheduling,
              let first = events.map(\.interval.start).filter({ $0 > now }).min()
        else { return nil }
        let date = first.addingTimeInterval(-ActivityPlanner.lead)
        guard date > now, let next = ActivityPlanner.live(events, now: date) else { return nil }
        return LivePlan(event: next, now: now, scheduled: date)
    }

    private init(event: CampusEvent, now: Date, scheduled: Date? = nil) {
        state = State(
            title: String(event.title.prefix(80)),
            category: event.category,
            symbol: event.symbol,
            location: String(event.location.prefix(60)),
            start: event.interval.start,
            end: event.interval.end
        )
        self.scheduled = scheduled
        stale = event.interval.start > now ? event.interval.start : event.interval.end
    }

    #if DEBUG
        func forSimulatedClock(offset: TimeInterval) -> LivePlan {
            // ActivityKit and the widget's timer views use system dates.
            var plan = self
            plan.state = State(title: state.title, category: state.category, symbol: state.symbol,
                               location: state.location,
                               start: state.start.addingTimeInterval(-offset),
                               end: state.end.addingTimeInterval(-offset), simulatedOffset: offset)
            plan.scheduled = scheduled?.addingTimeInterval(-offset)
            plan.stale = stale.addingTimeInterval(-offset)
            return plan
        }
    #endif
}

@MainActor
final class LiveActivityCoordinator {
    private typealias Live = Activity<CampusActivityAttributes>
    private var revision = 0

    #if DEBUG
        private var backgroundTask = UIBackgroundTaskIdentifier.invalid

        func allowSimulatedBackgroundUpdates(_ allowed: Bool) {
            if allowed {
                guard backgroundTask == .invalid else { return }
                backgroundTask = UIApplication.shared
                    .beginBackgroundTask(withName: "Simulated Live Activity") { [weak self] in
                        self?.allowSimulatedBackgroundUpdates(false)
                    }
            } else if backgroundTask != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundTask)
                backgroundTask = .invalid
            }
        }
    #endif

    /// Serialize replacements so a delayed dismissal cannot resurrect a previous event.
    func apply(_ plan: LivePlan?, canStart: Bool) async -> String? {
        revision += 1
        let request = revision
        let existing = Live.activities
            .filter { $0.activityState != .dismissed && $0.activityState != .ended }
        guard let plan, ActivityAuthorizationInfo().areActivitiesEnabled else {
            for activity in existing {
                guard revision == request else { return nil }
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            return nil
        }

        let content = ActivityContent(state: plan.state, staleDate: plan.stale, relevanceScore: 1)
        let keep = existing.first { activity in
            #if DEBUG
                if plan.state.simulatedOffset != nil, activity.activityState == .pending {
                    return activity.content.state == plan.state
                }
            #endif
            if plan.scheduled != nil {
                return activity.activityState == .pending && activity.content.state == plan.state
            }
            return activity.activityState == .active || activity.activityState == .stale
        }
        for activity in existing where activity.id != keep?.id {
            guard revision == request else { return nil }
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        guard revision == request, !Task.isCancelled else { return nil }
        if let keep {
            if keep.content.state != plan.state || keep.content.staleDate != plan.stale {
                await keep.update(content)
            }
            return nil
        }
        guard canStart else { return nil }
        do {
            if let date = plan.scheduled, date > Date() {
                let alert = AlertConfiguration(
                    title: "校园活动即将开始",
                    body: "请查看接下来的安排。",
                    sound: .default
                )
                _ = try Live.request(
                    attributes: CampusActivityAttributes(),
                    content: content,
                    style: .standard,
                    alertConfiguration: alert,
                    start: date
                )
            } else if plan.state.end > Date() {
                _ = try Live.request(attributes: CampusActivityAttributes(), content: content)
            }
            return nil
        } catch {
            return "无法开启实时活动，请检查系统权限，稍后重新打开 App。"
        }
    }
}

struct LiveActivitySync: ViewModifier {
    @Environment(AcademicStore.self) private var academic
    @Environment(LifeStore.self) private var life
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.scenePhase) private var phase
    @AppStorage("liveEnabled") private var enabled = true
    @AppStorage("liveSchedule") private var scheduleNext = false
    @State private var coordinator = LiveActivityCoordinator()

    private struct Input: Equatable {
        let ready: Bool
        let canStart: Bool
        let plan: LivePlan?
    }

    func body(content: Content) -> some View {
        let now = navigation.now
        let events = ActivityPlanner.events(
            schedule: academic.schedule,
            laundry: life.runs,
            now: now
        )
        var plan = enabled ? LivePlan
            .make(events: events, now: now, allowScheduling: scheduleNext) : nil
        let foreground = phase == .active
        var canSync = foreground
        #if DEBUG
            let skip = ProcessInfo.processInfo.environment["XCODE_RUNNING_FOR_PREVIEWS"] == "1" ||
                ProcessInfo.processInfo.arguments.contains("--ui-test")
            if let offset = navigation.simulatedOffset {
                plan = plan?.forSimulatedClock(offset: offset)
                canSync = true
            }
            canSync = canSync && !skip
            let needsBackgroundTime = !skip && enabled && navigation.isSimulatingTime && !foreground
        #endif
        let input = Input(ready: academic.restored && canSync, canStart: foreground, plan: plan)
        return content
            .task(id: input) {
                guard input.ready else { return }
                let message = await coordinator.apply(input.plan, canStart: input.canStart)
                guard !Task.isCancelled else { return }
                navigation.liveIssue = message
            }
        #if DEBUG
            .onChange(of: needsBackgroundTime, initial: true) { _, allowed in
                coordinator.allowSimulatedBackgroundUpdates(allowed)
            }
            .onDisappear { coordinator.allowSimulatedBackgroundUpdates(false) }
        #endif
    }
}

#if DEBUG
    #Preview("实时活动来源") { ActivityPage().modifier(LiveActivitySync()).exampleEnvironment() }
#endif
