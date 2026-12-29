import Foundation

nonisolated struct CourseBlock: Identifiable, Equatable {
    let first: Int
    var last: Int
    var courses: [Course]
    var id: Int { first }
}

nonisolated extension AcademicSchedule {
    /// Join adjacent rows only when the place, teacher and adjusted status agree.
    func meetings(week: Int, weekday: Int) -> [Course] {
        var result: [Course] = []
        for course in classes(week: week, weekday: weekday) {
            guard let slot = course.slot else { continue }
            if let index = result.lastIndex(where: {
                $0.colorKey == course.colorKey && $0.location == course.location && $0
                    .adjusted == course.adjusted &&
                    $0.code == course.code && $0.group == course.group &&
                    $0.slot?.last == slot.first - 1 && (slot.first - 1) % 4 != 0
            }) {
                result[index].slot?.last = slot.last
            } else {
                result.append(course)
            }
        }
        return result
    }

    /// Slice overlapping courses at each boundary; a tap reveals all the original details.
    func blocks(week: Int, weekday: Int, range: ClosedRange<Int>) -> [CourseBlock] {
        let courses = meetings(week: week, weekday: weekday)
        var result: [CourseBlock] = []
        for period in range {
            let entries = courses.filter {
                guard let slot = $0.slot else { return false }
                return (slot.first ... slot.last).contains(period)
            }
            guard !entries.isEmpty else { continue }
            if let last = result.last, last.last + 1 == period, last.courses == entries {
                result[result.count - 1].last = period
            } else {
                result.append(CourseBlock(first: period, last: period, courses: entries))
            }
        }
        return result
    }

    func periodRanges(week: Int) -> [ClosedRange<Int>] {
        let last = courses.compactMap { course -> Int? in
            guard let slot = course.slot, slot.weeks.contains(week) else { return nil }
            return slot.last
        }
        .max() ?? 8
        return last <= 8 ? [1 ... 4, 5 ... 8] : [1 ... 4, 5 ... 8, 9 ... last]
    }

    func nextExam(at now: Date) -> Exam? {
        exams.filter { ($0.interval?.end ?? .distantPast) > now }
            .min { ($0.interval?.start ?? .distantFuture) < ($1.interval?.start ?? .distantFuture) }
    }
}

nonisolated enum ExamBand: String, CaseIterable, Identifiable {
    case morning = "上午", afternoon = "下午", evening = "晚上"
    var id: String { rawValue }

    static func band(for date: Date) -> Self {
        let minute = CampusCalendar.minute(date)
        return minute < 720 ? .morning : (minute < 1080 ? .afternoon : .evening)
    }

    func entries(in exams: [Exam]) -> [Exam] {
        exams.filter { exam in
            guard let start = exam.interval?.start else { return false }
            return Self.band(for: start) == self
        }
    }
}
