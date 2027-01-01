import SwiftUI

struct StudyPage: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var section = "课表"
    private var exams: Bool { section == "考试" }
    @State private var courseWeek: Int?
    @State private var examWeek: Int?
    @AppStorage("examsInWeek") private var weekMode = false

    var body: some View {
        VStack(spacing: 0) {
            header(academic.schedule)
            if let schedule = academic.schedule {
                if section == "成绩" { GradeList(term: schedule.term).transition(.identity) }
                else { content(schedule).id(schedule.term).transition(.identity) }
            } else {
                ScrollView {
                    if !academic.isSignedIn { LoginInvitation().padding(19) }
                    else {
                        ContentUnavailableView {
                            Label("暂无教务数据", systemImage: "calendar.badge.exclamationmark")
                        } description: {
                            Text(academic.message ?? "请到设置同步课表与考试。")
                        } actions: { Button("打开设置") { navigation.tab = .settings } }
                    }
                }
            }
        }
        .foregroundStyle(Color.ink)
        .background(Color.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: academic.schedule?.term) { courseWeek = nil; examWeek = nil }
        #if DEBUG
            .onChange(of: navigation.simulatedOffset) { courseWeek = nil; examWeek = nil }
        #endif
    }

    private func header(_ schedule: AcademicSchedule?) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) {
                CampusTabs(labels: ["课表", "考试", "成绩"], value: $section)
                Spacer(minLength: 0)
                headerControls(schedule)
            }
            VStack(alignment: .leading, spacing: 4) {
                CampusTabs(labels: ["课表", "考试", "成绩"], value: $section)
                HStack {
                    Spacer(minLength: 0)
                    headerControls(schedule)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private func headerControls(_ schedule: AcademicSchedule?) -> some View {
        HStack(spacing: 4) {
            if academic.busy { ProgressView() }
            if let schedule, section != "成绩", !exams || weekMode {
                WeekControls(term: schedule.term, range: schedule.weekRange,
                             marked: exams ? schedule.examWeeks : schedule.courseWeeks,
                             current: schedule.term.week(of: navigation.now),
                             week: selection(for: schedule))
            }
        }
    }

    private func selection(for schedule: AcademicSchedule) -> Binding<Int> {
        let current = schedule.term.week(of: navigation.now)
        let range = schedule.weekRange
        let courseStart = range.contains(current) ? current : 1
        let examStart = schedule.nextExam(at: navigation.now)?
            .interval
            .map { schedule.term.week(of: $0.start) }
            ?? schedule.examWeeks.max() ?? courseStart
        let fallback = exams ? examStart : courseStart
        return Binding(get: {
            let value = (exams ? examWeek : courseWeek) ?? fallback
            return range.contains(value) ? value : fallback
        }, set: { new in
            guard range.contains(new) else { return }
            if exams { examWeek = new } else { courseWeek = new }
        })
    }

    private func content(_ schedule: AcademicSchedule) -> some View {
        let binding = selection(for: schedule)
        let week = binding.wrappedValue
        let now = navigation.now
        return ScrollView {
            LazyVStack(spacing: 6, pinnedViews: [.sectionHeaders]) {
                if academic.isExample || academic.message != nil {
                    Text(academic.isExample ? "示例数据" : "同步未完成 · 当前为离线数据")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                }
                if exams {
                    VStack(alignment: .trailing, spacing: 8) {
                        if let next = schedule.nextExam(at: now), let span = next.interval {
                            ExamCountdown(exam: next, span: span, now: now)
                        }
                        ExamViewToggle(weekMode: $weekMode)
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.horizontal, 10)
                }
                if exams && !weekMode {
                    ExamList(schedule: schedule, now: now)
                        .padding(.horizontal, 10)
                        .transition(.opacity)
                } else {
                    Section {
                        Group {
                            if exams {
                                ExamWeek(schedule: schedule, week: week, now: now)
                            } else {
                                CourseWeek(schedule: schedule, week: week, now: now)
                            }
                        }
                        .id("\(week)-\(exams)")
                        .transition(.opacity)
                    } header: {
                        WeekHeader(
                            days: schedule.term.days(in: week),
                            now: now,
                            onSelectDay: exams ? nil : { day in
                                let rows = schedule.meetings(week: week, weekday: day)
                                if !rows.isEmpty { navigation.destination = .courses(rows) }
                            }
                        )
                    }
                }
                Text(schedule.term.label).font(.caption).foregroundStyle(Color.muted).padding(
                    .vertical,
                    14
                )
            }
            .padding(.horizontal, 9)
            .padding(.bottom, 14)
            .animation(.campus(reduceMotion), value: week)
            .animation(.campus(reduceMotion), value: exams)
            .animation(.campus(reduceMotion), value: weekMode)
        }
        .refreshable { if !academic.needsLogin { await academic.updates.refreshStudy(academic) } }
        .simultaneousGesture(DragGesture(minimumDistance: 26).onEnded { value in
            guard !exams || weekMode, abs(value.translation.width) > 55,
                  abs(value.translation.width) > 2 * abs(value.translation.height) else { return }
            binding.wrappedValue += value.translation.width < 0 ? 1 : -1
        })
    }
}

private struct ExamViewToggle: View {
    @Binding var weekMode: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let segmentWidth: CGFloat = 52

    var body: some View {
        Button {
            withAnimation(.campus(reduceMotion)) { weekMode.toggle() }
        } label: {
            HStack(spacing: 0) {
                icon("list.bullet", selected: !weekMode)
                icon("calendar", selected: weekMode)
            }
            .background(alignment: .leading) {
                Capsule()
                    .fill(Color.ink)
                    .frame(width: segmentWidth)
                    .offset(x: weekMode ? segmentWidth : 0)
            }
            .padding(3)
            .glassEffect(.regular.interactive(), in: .capsule)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("考试视图")
        .accessibilityValue(weekMode ? "周视图" : "列表视图")
        .accessibilityHint(weekMode ? "切换到列表视图" : "切换到周视图")
        .accessibilityIdentifier("examViewMode")
        .campusFeedback(.selection, trigger: weekMode)
    }

    private func icon(_ symbol: String, selected: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(selected ? Color.canvas : Color.ink)
            .frame(width: segmentWidth, height: 34)
    }
}

struct CampusTabs: View {
    let labels: [String]
    @Binding var value: String
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(labels, id: \.self) { tab($0) }
        }
        .campusFeedback(.selection, trigger: value)
    }

    private func tab(_ title: String) -> some View {
        let selected = value == title
        return Button {
            withAnimation(.campus(reduceMotion)) { value = title }
        } label: {
            Text(title)
                .font(.headline.bold())
                .foregroundStyle(selected ? Color.canvas : Color.muted)
                .padding(.horizontal, 10)
                .frame(minWidth: 44, minHeight: 38)
                .background {
                    if selected { Capsule().fill(Color.ink).matchedGeometryEffect(
                        id: "selected",
                        in: selection
                    ) }
                }
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(labels
            .contains("全部") ? "filter-" + title : ["考试": "showExams", "课表": "showCourses"][title] ??
            title)
    }
}

#if DEBUG
    #Preview("学习") { NavigationStack { StudyPage() }.exampleEnvironment() }
    #Preview("学习选项") {
        @Previewable @State var section = "课表"
        CampusTabs(labels: ["课表", "考试", "成绩"], value: $section)
    }
#endif
