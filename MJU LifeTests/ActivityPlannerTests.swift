import ActivityKit
import Foundation
@testable import MJU_Life
import Testing

struct ActivityPlannerTests {
    let now = CampusCalendar.time(600, on: CampusCalendar.date(2026, 12, 29)!)

    func interval(_ offset: TimeInterval, _ duration: TimeInterval = 3600) -> DateInterval {
        DateInterval(start: now.addingTimeInterval(offset), duration: duration)
    }

    func exam(_ offset: TimeInterval) -> CampusEvent {
        let span = interval(offset)
        let row = Exam(title: "考试", timeText: span.timeText, interval: span)
        return CampusEvent(source: .exam(row), interval: span)
    }

    @Test func activityOrderAndThirtyMinuteCutoff() throws {
        let course = CampusEvent(source: .lesson(Course(title: "课程")), interval: interval(-100))
        let run = LaundryRun(kind: .washer, label: "", interval: interval(-300))
        let laundry = CampusEvent(source: .laundry(run), interval: run.interval)
        let events = [exam(1800), exam(5400), laundry, course, exam(-3600)]
        #expect(ActivityPlanner.today(events, now: now).map(\.title) == ["课程", "洗衣计时", "考试", "考试"])
        #expect(ActivityPlanner.live(events, now: now)?.title == "考试")
        #expect(ActivityPlanner.live([laundry, course, exam(1801)], now: now) == course)
        #expect(ActivityPlanner.live([laundry, exam(1801)], now: now) == laundry)
        #expect(ActivityPlanner.live([exam(-3600), exam(1801)], now: now) == nil)
        #expect(ActivityPlanner.nextChange([exam(1801)], after: now) == now.addingTimeInterval(1))
        #expect(LivePlan.make(events: [exam(4500)], now: now, allowScheduling: false) == nil)
        let pending = try #require(LivePlan.make(events: [exam(4500)], now: now, allowScheduling: true))
        #expect(pending.scheduled == now.addingTimeInterval(2700))
        let atStart = try #require(LivePlan.make(events: [exam(0)], now: now, allowScheduling: true))
        #expect(atStart.scheduled == nil)
        #expect(atStart.stale == now.addingTimeInterval(3600))
    }

    @Test func midnightSeparatesTodayButNotLiveWindow() {
        let evening = CampusCalendar.time(1430, on: now)
        let nextDay = exam(850 * 60)
        let ongoing = exam(810 * 60)
        #expect(ActivityPlanner.today([nextDay, ongoing], now: evening) == [ongoing])
        #expect(ActivityPlanner.live([nextDay], now: evening) == nextDay)
        #expect(ActivityPlanner.today([nextDay, ongoing], now: evening.addingTimeInterval(720)).count == 2)
    }

    #if DEBUG
        @Test func simulatedLiveActivityUsesSystemDeadlinesAndShowsCampusTime() throws {
            let event = exam(2700)
            let campusTime = event.interval.timeText
            for offset: TimeInterval in [-432_000, 432_000] {
                let systemNow = now.addingTimeInterval(-offset)
                let pending = try #require(LivePlan.make(events: [event], now: now, allowScheduling: true))
                    .forSimulatedClock(offset: offset)
                #expect(pending.scheduled == systemNow.addingTimeInterval(900))
                #expect(pending.state.start == systemNow.addingTimeInterval(2700))
                #expect(pending.stale == pending.state.start)
                #expect(pending.state.timeText == campusTime)

                let started = try #require(LivePlan.make(events: [event], now: event.interval.start, allowScheduling: true))
                    .forSimulatedClock(offset: offset)
                #expect(started.scheduled == nil)
                #expect(started.state == pending.state)
                #expect(started.stale == systemNow.addingTimeInterval(6300))
                #expect(started.stale == started.state.end)
                #expect(LivePlan.make(events: [event], now: event.interval.end, allowScheduling: true) == nil)
            }
        }

        #if targetEnvironment(simulator)
            @Test @MainActor func simulatedLiveActivityUpdatesAndEndsThroughActivityKit() async throws {
                try #require(Activity<CampusActivityAttributes>.activities.isEmpty)
                let systemNow = Date.now
                let offset = now.timeIntervalSince(systemNow)
                let event = exam(30)
                let upcoming = try #require(LivePlan.make(events: [event], now: now, allowScheduling: false))
                    .forSimulatedClock(offset: offset)
                let started = try #require(LivePlan.make(events: [event], now: event.interval.start, allowScheduling: false))
                    .forSimulatedClock(offset: offset)
                let coordinator = LiveActivityCoordinator()

                let startError = await coordinator.apply(upcoming, canStart: true)
                #expect(startError == nil)
                let activity = try #require(Activity<CampusActivityAttributes>.activities.first)
                #expect(activity.content.state == upcoming.state)
                #expect(activity.content.staleDate == upcoming.state.start)

                let updateError = await coordinator.apply(started, canStart: false)
                // ActivityKit delivers the content change asynchronously.
                let clock = ContinuousClock()
                let deadline = clock.now + .seconds(2)
                while activity.content.staleDate != started.state.end, clock.now < deadline {
                    try await clock.sleep(for: .milliseconds(50))
                }
                let updatedStaleDate = activity.content.staleDate

                let endError = await coordinator.apply(nil, canStart: false)
                #expect(updateError == nil)
                #expect(updatedStaleDate == started.state.end)
                #expect(endError == nil)
                #expect(Activity<CampusActivityAttributes>.activities.isEmpty)
            }
        #endif
    #endif

    @Test func schoolEventsIgnoreUncertainTimes() {
        let term = Term.current(at: now)
        let slot = CourseSlot(weekday: 2, first: 1, last: 2, weeks: [18])
        let course = Course(title: "高等数学", slot: slot)
        let exam = Exam(title: "物理", timeText: "待定", interval: nil)
        let schedule = AcademicSchedule(term: term, fetchedAt: now, courses: [course], exams: [exam])
        let events = ActivityPlanner.events(schedule: schedule, laundry: [], now: now)
        #expect(events.count == 1)
        #expect(events.first?.interval.end == now.addingTimeInterval(600))
        #expect(ActivityPlanner.today(events, now: now.addingTimeInterval(600)).isEmpty)
    }

    @Test func mergedAndOverlappingLessons() {
        let term = Term.current(at: now)
        func lesson(_ title: String, _ first: Int, _ last: Int, _ room: String = "A") -> Course {
            Course(title: title, slot: CourseSlot(weekday: 2, first: first, last: last, weeks: [18]), room: room)
        }
        let courses = [lesson("高数", 1, 1), lesson("高数", 2, 3), lesson("英语", 3, 4),
                       lesson("英语", 5, 6, "B"), lesson("实验", 9, 11)]
        let schedule = AcademicSchedule(term: term, fetchedAt: now, courses: courses)
        let blocks = schedule.blocks(week: 18, weekday: 2, range: 1 ... 4)
        #expect(blocks.map(\.first) == [1, 3, 4])
        #expect(blocks.map(\.last) == [2, 3, 4])
        #expect(blocks.map(\.courses.count) == [1, 2, 1])
        #expect(schedule.periodRanges(week: 18).last == 9 ... 11)
        #expect(schedule.periodRanges(week: 17).count == 2)
    }

    @Test @MainActor func countdownFormatting() {
        #expect(CountdownText.display(-5, days: false) == "00:00:00")
        #expect(CountdownText.display(3599, days: false) == "00:59:59")
        #expect(CountdownText.display(86401, days: true) == "1天 00:00:01")
    }
}
