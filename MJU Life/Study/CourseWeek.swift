import SwiftUI

struct CourseWeek: View {
    let schedule: AcademicSchedule
    let week: Int
    let now: Date
    @Environment(CampusNavigation.self) private var navigation

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !schedule.courseWeeks.contains(week) {
                Label("本周没有排课", systemImage: "calendar.badge.checkmark")
                    .font(.subheadline)
                    .foregroundStyle(Color.muted)
                    .frame(maxWidth: .infinity)
                    .padding(28)
                    .campusCard()
            } else {
                ForEach(schedule.periodRanges(week: week), id: \.lowerBound) { range in
                    CoursePeriodGrid(schedule: schedule, week: week, now: now, range: range)
                }
            }
            if !schedule.extras.isEmpty {
                Text("实践与其他课程").font(.headline).padding(.top, 7)
                ForEach(schedule.extras) { course in
                    Button { navigation.destination = .courses([course]) } label: {
                        HStack(spacing: 10) {
                            Circle().fill(schedule.color(for: course).ink).frame(
                                width: 8,
                                height: 8
                            )
                            Text(course.title).font(.subheadline.bold())
                            Spacer()
                            Text(course.weekText).font(.caption).foregroundStyle(Color.muted)
                            Image(systemName: "chevron.right")
                                .font(.caption.bold())
                                .foregroundStyle(Color.muted)
                        }
                        .padding(16)
                        .campusCard(radius: 16)
                    }.buttonStyle(.plain)
                }
            }
            if schedule.usesStandardPeriods {
                Notice(text: "未获取到校区作息，当前采用默认节次。").padding(.horizontal, 6)
            }
        }
    }
}

struct CoursePeriodGrid: View {
    let schedule: AcademicSchedule
    let week: Int
    let now: Date
    let range: ClosedRange<Int>
    @Environment(CampusNavigation.self) private var navigation
    @ScaledMetric(relativeTo: .caption) private var row: CGFloat = 69

    var body: some View {
        let height = min(96, max(66, row))
        let days = schedule.term.days(in: week)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ForEach(Array(range), id: \.self) { number in
                    let period = schedule.periods[number - 1]
                    VStack(spacing: 2) {
                        Text(verbatim: "\(number)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.ink)
                        Text(period.from)
                        Text(period.to)
                    }
                    .font(.system(size: 10.5, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.muted)
                    .frame(width: WeekHeader.axis, height: height)
                    .overlay(alignment: .bottom) {
                        Rectangle().fill(Color.hairline).frame(height: 0.5)
                    }
                }
            }
            ForEach(1 ... 7, id: \.self) { day in
                let isToday = CampusCalendar.calendar.isDate(days[day - 1], inSameDayAs: now)
                let blocks = schedule.blocks(week: week, weekday: day, range: range)
                GeometryReader { box in
                    VStack(spacing: 0) {
                        ForEach(Array(range), id: \.self) { _ in
                            Rectangle()
                                .fill(isToday ? Color.cobalt.opacity(0.055) : Color.clear)
                                .frame(height: height)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(Color.hairline).frame(height: 0.5)
                                }
                        }
                    }
                    .overlay(alignment: .leading) {
                        Rectangle().fill(Color.hairline).frame(width: 0.5)
                    }
                    ForEach(blocks) { block in
                        let rows = block.last - block.first + 1
                        Button { navigation.destination = .courses(block.courses) } label: {
                            CourseTile(block: block, swatch: schedule.color(for: block.courses[0]))
                                .frame(
                                    width: max(1, box.size.width - 2.5),
                                    height: CGFloat(rows) * height - 4
                                )
                                .clipShape(.rect(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(
                            "\(CampusCalendar.weekdays[day - 1]) 第\(block.first)至\(block.last)节，\(block.courses.map(\.title).joined(separator: "、"))"
                        )
                        .accessibilityIdentifier("course-\(day)-\(block.first)")
                        .offset(x: 1.5, y: CGFloat(block.first - range.lowerBound) * height + 2)
                    }
                }
            }
        }
        .frame(height: height * CGFloat(range.count))
        .background(Color.paper)
        .clipShape(.rect(cornerRadius: 15))
    }
}

struct CourseTile: View {
    let block: CourseBlock
    let swatch: Swatch

    var body: some View {
        let single = block.first == block.last
        let course = block.courses[0]
        VStack(spacing: single ? 2 : 6) {
            if block.courses.count > 1 {
                Text(block.courses.map(\.title).joined(separator: " / "))
                    .font(.system(size: 11.5, weight: .bold))
                    .lineLimit(single ? 2 : 5)
                Text("\(block.courses.count) 门")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(
                        Color.brand,
                        in: Capsule()
                    )
            } else {
                Text(course.title)
                    .font(.system(size: 12, weight: .bold))
                    .lineLimit(single ? 2 : 4)
                    .layoutPriority(1)
                if !single && !course.teacher.isEmpty {
                    Text(course.teacher).font(.system(size: 10.5)).lineLimit(2)
                }
                Text(course.room.isEmpty ? "待定" : course.room)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(single ? 1 : 2)
            }
        }
        .minimumScaleFactor(0.8)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 2)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(swatch.ink)
        .background(swatch.fill)
        .overlay(alignment: .topTrailing) {
            if course.adjusted {
                Circle().fill(Swatch.purple.ink).frame(width: 6, height: 6).padding(4)
            }
        }
    }
}

#if DEBUG
    #Preview("课表") {
        ScrollView { CourseWeek(schedule: Examples.schedule(), week: 9, now: .now) }
            .exampleEnvironment()
    }

    #Preview("下午课程") {
        CoursePeriodGrid(schedule: Examples.schedule(), week: 10, now: .now, range: 5 ... 8)
            .exampleEnvironment()
    }

    #Preview("课程块") {
        CourseTile(
            block: CourseBlock(first: 1, last: 2, courses: [Examples.schedule().courses[0]]),
            swatch: .blue
        )
        .frame(width: 47, height: 132)
    }
#endif
