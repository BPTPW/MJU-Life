import SwiftUI

struct ExamWeek: View {
    let schedule: AcademicSchedule
    let week: Int
    let now: Date
    @Environment(CampusNavigation.self) private var navigation

    var body: some View {
        let days = schedule.term.days(in: week)
        let next = schedule.nextExam(at: now)
        VStack(spacing: 11) {
            if schedule.examWeeks.contains(week) {
                ForEach(ExamBand.allCases) { band in
                    let entries = band.entries(in: schedule.exams)
                    if !entries.isEmpty {
                        bandRow(band, entries: entries, days: days, next: next)
                    }
                }
            } else {
                ContentUnavailableView("本周没有考试", systemImage: "calendar.badge.checkmark",
                                       description: Text("点按周次可查看有考试的周。"))
                    .padding(.vertical, 24)
                    .campusCard()
            }
            if schedule.exams.contains(where: { $0.interval == nil }) {
                Notice(text: "时间待定的考试保留在列表中。").padding(.horizontal, 5)
            }
        }
    }

    private func bandRow(_ band: ExamBand, entries: [Exam], days: [Date],
                         next: Exam?) -> some View
    {
        let times = entries.compactMap(\.interval)
        let first = times.map { CampusCalendar.minute($0.start) }.min() ?? 0
        let last = times.map { CampusCalendar.minute($0.end) }.max() ?? 0
        let columns = days.map { day in
            entries.filter { exam in
                exam.interval
                    .map { CampusCalendar.calendar.isDate($0.start, inSameDayAs: day) } == true
            }
        }
        let rows = max(1, columns.map(\.count).max() ?? 0)
        return HStack(spacing: 0) {
            VStack(spacing: 2) {
                Text(CampusCalendar.clock(first))
                Spacer()
                Text(band.rawValue)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.ink)
                Spacer()
                Text(CampusCalendar.clock(last))
            }
            .font(.system(size: 10.5, design: .rounded))
            .foregroundStyle(Color.muted)
            .frame(width: WeekHeader.axis)
            .padding(.vertical, 12)
            ForEach(days.indices, id: \.self) { index in
                let current = CampusCalendar.calendar.isDate(days[index], inSameDayAs: now)
                VStack(spacing: 3) {
                    ForEach(columns[index]) { exam in
                        Button { navigation.destination = .exam(exam) } label: {
                            ExamTile(exam: exam, now: now, next: exam.id == next?.id)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("examTile-\(index)")
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(1.5)
                .background(current ? Color.cobalt.opacity(0.06) : Color.clear)
                .overlay(alignment: .leading) { Rectangle().fill(Color.hairline).frame(width: 0.5) }
            }
        }
        .frame(height: CGFloat(rows) * 145)
        .background(Color.paper)
        .clipShape(.rect(cornerRadius: 15))
    }
}

struct ExamTile: View {
    let exam: Exam
    let now: Date
    let next: Bool

    var body: some View {
        if let span = exam.interval {
            let live = span.isOngoing(at: now)
            let swatch: Swatch = span.end <= now ? .slate : next ? .amber : .blue
            VStack(spacing: 7) {
                Text(exam.title).font(.system(size: 12, weight: .bold)).lineLimit(4)
                Text(CampusCalendar.clock(span.start) + "\n" + CampusCalendar.clock(span.end))
                    .font(.system(size: 10.5).monospacedDigit())
                Text(exam.room.isEmpty ? "待定" : exam.room)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(2)
            }
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.78)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(live ? .white : swatch.ink)
            .background(live ? Color.brand : swatch.fill, in: .rect(cornerRadius: 10))
        }
    }
}

#if DEBUG
    #Preview("考试周") {
        ExamWeek(schedule: Examples.schedule(), week: 9, now: .now).exampleEnvironment()
    }

    #Preview("考试块") {
        ExamTile(exam: Examples.schedule().exams[0], now: .now, next: true)
            .frame(width: 48, height: 145)
    }
#endif
