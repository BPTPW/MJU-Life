import Foundation
@testable import MJU_Life
import Testing

struct AcademicTimeTests {
    @Test func campusWeekAndTimeZone() throws {
        let term = Term(year: 2026, semester: .autumn)
        let end = try #require(CampusCalendar.date(2026, 12, 29))
        #expect(term.week(of: end) == 18)
        #expect(term.week(of: term.firstMonday.addingTimeInterval(-1)) == 0)
        #expect(CampusCalendar.weekday(term.date(week: 2, weekday: 7)) == 7)
        #expect(CampusCalendar.shortDate(term.date(week: 18, weekday: 7)) == "1/3")
        #expect(Term.current(at: end).id == "2026-3")
        #expect(Term.current(at: term.date(week: 27)).id == "2026-12")
        #expect(ClassPeriod.standard.map(\.from) == [
            "08:30", "09:25", "10:30", "11:25", "14:00", "14:55",
            "15:50", "16:45", "18:30", "19:25", "20:20", "21:15",
        ])
    }

    @Test func discontinuousWeeksAndBoundaries() throws {
        #expect(try AcademicTimeParser.weeks("3-5周(单),9-11周,13周") == [3, 5, 9, 10, 11, 13])
        #expect(try AcademicTimeParser.weeks("第 7 周，6-10周（双）、第8周") == [6, 7, 8, 10])
        for invalid in ["待定", "0", "5-1", "1-99", "1周(双)", "1-2周，"] {
            #expect(throws: CampusError.self) { try AcademicTimeParser.weeks(invalid) }
        }
        #expect(throws: CampusError.self) { try AcademicTimeParser.slot(day: "1", periods: "13", weeks: "1") }
        #expect(try AcademicTimeParser.slot(day: "7", periods: "第10-12节", weeks: "1").last == 12)
    }

    @Test func examIntervals() throws {
        let interval = try #require(AcademicTimeParser.exam("2027-01-06（9:00-11:00）"))
        #expect(interval.duration == 7200)
        #expect(CampusCalendar.clock(interval.start) == "09:00")
        #expect(AcademicTimeParser.exam("2027年1月6日 周三 09：00 至 11：00") == interval)
        for invalid in ["待定", "2027-02-29 09:00-11:00", "2027-01-06 12:00-11:00", "2027-01-06 22:10-24:10"] {
            #expect(AcademicTimeParser.exam(invalid) == nil)
        }
    }
}

#if DEBUG
    @MainActor
    struct DebugTimeTests {
        @Test func simulatedClockAdvancesAndRestores() {
            let navigation = CampusNavigation()
            let systemNow = Date(timeIntervalSince1970: 1_800_000_000)
            let selected = systemNow.addingTimeInterval(-86400)
            navigation.setSimulatedTime(selected, systemNow: systemNow)
            #expect(navigation.isSimulatingTime)
            #expect(navigation.now == selected)
            let later = systemNow.addingTimeInterval(60)
            #expect(navigation.appTime(at: later) == selected.addingTimeInterval(60))
            #expect(navigation.systemTime(for: selected.addingTimeInterval(60)) == later)

            navigation.restoreSystemTime(systemNow: later)
            #expect(!navigation.isSimulatingTime)
            #expect(navigation.now == later)
            #expect(navigation.appTime(at: later) == later)
            #expect(navigation.systemTime(for: later) == later)
        }

        @Test func simulatedTimersAreDiscardedOnRestore() {
            let life = LifeStore(ephemeral: true)
            let systemNow = Date(timeIntervalSince1970: 1_800_000_000)
            let realRun = LaundryRun(kind: .washer, label: "原有计时",
                                     interval: DateInterval(start: systemNow, duration: 600))
            #expect(life.start(realRun, now: systemNow))

            life.beginTimeSimulation()
            let simulatedNow = systemNow.addingTimeInterval(-86400)
            let simulatedRun = LaundryRun(kind: .dryer, label: "模拟计时",
                                          interval: DateInterval(start: simulatedNow, duration: 600))
            life.stop(realRun)
            #expect(life.start(simulatedRun, now: simulatedNow))
            life.removeExpired(now: simulatedRun.interval.end)
            life.beginTimeSimulation()
            #expect(life.runs == [simulatedRun])

            life.endTimeSimulation(now: systemNow)
            #expect(life.runs == [realRun])
        }
    }
#endif
