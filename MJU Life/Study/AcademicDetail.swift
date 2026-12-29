import SwiftUI

struct AcademicDetail: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    var courses: [Course] = []
    var exam: Exam?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let exam { examInfo(exam) }
                ForEach(courses) { course in
                    DetailPanel(
                        title: course.title,
                        color: academic.schedule?.color(for: course) ?? .blue,
                        fields: courseFields(course),
                        showsAdjustment: course.adjusted
                    )
                }
            }.padding(18)
        }
        .navigationTitle(exam != nil ? "考试详情" : courses.count > 1 ? "课程安排" : "课程详情")
        .navigationBarTitleDisplayMode(.inline)
        .background(Color.canvas)
        .textSelection(.enabled)
    }

    private func courseFields(_ course: Course) -> [(String, String)] {
        let periods = academic.schedule?.periods ?? ClassPeriod.standard
        var rows: [(String, String)] = []
        if let slot = course.slot {
            rows.append(("时间", CampusCalendar.weekdays[slot.weekday - 1] + " · " + slot.periodText))
            if let interval = slot.interval(day: navigation.now, periods: periods) {
                rows.append(("作息", interval.timeText))
            }
        }
        rows += [("周次", course.weekText), ("教师", course.teacher), ("地点", course.location),
                 ("类型", course.extraKind), ("安排", course.arrangement), ("课程号", course.code),
                 ("教学班", course.group), ("学分", course.credits), ("类别", course.category),
                 ("考核", course.assessment), ("授课", course.mode)]
        return rows
    }

    private func examInfo(_ exam: Exam) -> some View {
        let day = exam.interval
            .map {
                CampusCalendar.dayLabel($0.start, year: true) + " · " + CampusCalendar
                    .weekdayLabel($0.start)
            }
        let time = exam.interval?.timeText ?? (exam.timeText.isEmpty ? "时间待定" : exam.timeText)
        return DetailPanel(title: exam.title, color: .amber, fields: [
            ("日期", day ?? ""), ("时间", time), ("考场", exam.location.isEmpty ? "待定" : exam.location),
            ("座位", exam.seat.isEmpty ? "待定" : exam.seat + " 号座"),
            ("考试", exam.name), ("方式", exam.method), ("教师", exam.teacher), ("课程号", exam.code),
            ("学院", exam.college), ("备注", exam.notes),
        ])
    }
}

struct DetailPanel: View {
    let title: String
    let color: Swatch
    let fields: [(String, String)]
    var showsAdjustment = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title)
                    .font(.title2.bold())
                    .foregroundStyle(color.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if showsAdjustment {
                    Text("调课")
                        .font(.caption.bold())
                        .foregroundStyle(Swatch.purple.fill)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Swatch.purple.ink, in: .rect(cornerRadius: 5))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(19)
            .background(color.fill)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 15) {
                ForEach(fields.indices, id: \.self) { index in
                    let field = fields[index]
                    if !field.1.isEmpty {
                        GridRow(alignment: .firstTextBaseline) {
                            Text(field.0).font(.subheadline).foregroundStyle(Color.muted)
                            Text(field.1)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Color.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }.padding(19)
        }
        .clipShape(.rect(cornerRadius: 22))
        .campusCard()
    }
}

#if DEBUG
    #Preview("课程详情") {
        NavigationStack { AcademicDetail(courses: [Examples.schedule().courses[3]]) }
            .exampleEnvironment()
    }

    #Preview("考试详情") {
        NavigationStack { AcademicDetail(exam: Examples.schedule().exams[0]) }.exampleEnvironment()
    }

    #Preview("信息栏") {
        DetailPanel(title: "大学英语", color: .blue, fields: [("时间", "08:30 – 10:10"), ("地点", "1A203")])
            .padding()
    }
#endif
