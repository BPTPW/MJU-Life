import Foundation

nonisolated struct CampusMessage: Identifiable, Codable, Equatable {
    enum Category: String, Codable, CaseIterable {
        case course = "调课"
        case exam = "考试"
        case grade = "成绩"
        case student = "学工"
        case power = "用电"
    }

    var id = UUID().uuidString
    let category: Category
    let title: String
    let body: String
    var date = Date.now
    var unread = true
}

nonisolated enum ScheduleChanges {
    private struct Entry: Hashable {
        let title, description: String
        let order: Double
    }

    private static func entries(_ schedule: AcademicSchedule, exams: Bool) -> [Entry] {
        if exams {
            return schedule.exams.map { exam in
                let details = [
                    exam.timeText, exam.location, exam.seat.isEmpty ? "" : "座位 " + exam.seat,
                    exam.name,
                    exam.method, exam.notes,
                ]
                return Entry(
                    title: exam.title,
                    description: details.filter { !$0.isEmpty }.joined(separator: " · "),
                    order: exam.interval?.start.timeIntervalSince1970 ?? .greatestFiniteMagnitude
                )
            }
        }
        return (schedule.courses + schedule.extras).flatMap { course -> [Entry] in
            let detail = [course.location, course.teacher]
                .filter { !$0.isEmpty }
                .joined(separator: " · ")
            guard let slot = course.slot, !slot.weeks.isEmpty else {
                return [
                    Entry(
                        title: course.title,
                        description: [course.weekText, course.arrangement, detail]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · "),
                        order: .greatestFiniteMagnitude
                    ),
                ]
            }
            return Set(slot.weeks).map { week in
                let day = ["", "一", "二", "三", "四", "五", "六", "日"][min(7, max(0, slot.weekday))]
                let time = "第 \(week) 周 周\(day) \(slot.periodText)"
                return Entry(
                    title: course.title, description: detail.isEmpty ? time : time + " · " + detail,
                    order: Double(week * 1000 + slot.weekday * 100 + slot.first)
                )
            }
        }
    }

    static func messages(from old: AcademicSchedule?,
                         to next: AcademicSchedule) -> [CampusMessage]
    {
        guard let old, old.term.id == next.term.id else { return [] }
        var messages: [CampusMessage] = []
        for exams in [false, true] {
            let before = entries(old, exams: exams)
            let after = entries(next, exams: exams)
            var counts: [Entry: Int] = [:]
            for item in before {
                counts[item, default: 0] -= 1
            }
            for item in after {
                counts[item, default: 0] += 1
            }
            let category: CampusMessage.Category = exams ? .exam : .course
            let name = exams ? "考试" : "课程"
            let groups = Dictionary(grouping: counts.keys.filter { counts[$0] != 0 }, by: \.title)
            for title in groups.keys.sorted() {
                let ordered = groups[title]!.sorted {
                    ($0.order, $0.description) < ($1.order, $1.description)
                }
                let removed = ordered.flatMap { Array(
                    repeating: $0,
                    count: max(0, -(counts[$0] ?? 0))
                ) }
                let added = ordered.flatMap { Array(repeating: $0, count: max(0, counts[$0] ?? 0)) }
                for index in 0 ..< max(removed.count, added.count) {
                    let action: String
                    let body: String
                    if index >= removed.count {
                        action = "新增" + name
                        body = added[index].description
                    } else if index >= added.count {
                        action = name + "移除"
                        body = removed[index].description
                    } else {
                        action = exams ? "考试调整" : "调课"
                        body = "原　" + removed[index].description + "\n现　" + added[index].description
                    }
                    messages.append(
                        CampusMessage(
                            category: category,
                            title: action + " · " + title,
                            body: body
                        )
                    )
                }
            }
        }
        return messages
    }
}
