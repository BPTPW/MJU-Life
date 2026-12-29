import SwiftUI

struct StudyPage: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exams = false
    @State private var courseWeek: Int?
    @State private var examWeek: Int?
    @AppStorage("examsInWeek") private var weekMode = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                StudyTabs(exams: $exams)
                Spacer()
                if exams {
                    Button {
                        withAnimation(.campus(reduceMotion)) { weekMode.toggle() }
                    } label: {
                        Image(systemName: weekMode ? "list.bullet" : "calendar")
                            .contentTransition(.symbolEffect(.replace))
                            .font(.system(size: 18, weight: .semibold)).frame(width: 30, height: 32)
                    }
                    .buttonStyle(.glass)
                    .accessibilityLabel(weekMode ? "切换到考试列表" : "切换到考试周视图")
                    .accessibilityIdentifier("examViewMode")
                    .campusFeedback(.selection, trigger: weekMode)
                }
                if academic.busy { ProgressView().padding(.leading, 10) }
            }
            .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 12)
            if let schedule = academic.schedule {
                content(schedule)
                    .id(schedule.term)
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
        .foregroundStyle(Color.ink).background(Color.canvas)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: academic.schedule?.term) { courseWeek = nil; examWeek = nil }
        #if DEBUG
        .onChange(of: navigation.simulatedOffset) { courseWeek = nil; examWeek = nil }
        #endif
    }

    private func selection(for schedule: AcademicSchedule) -> Binding<Int> {
        let current = schedule.term.week(of: navigation.now)
        let range = schedule.weekRange
        let courseStart = range.contains(current) ? current : 1
        let examStart = schedule.nextExam(at: navigation.now)?.interval.map { schedule.term.week(of: $0.start) }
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
        let current = schedule.term.week(of: now)
        return ScrollView {
            LazyVStack(spacing: 6, pinnedViews: [.sectionHeaders]) {
                if academic.isExample || academic.message != nil {
                    Text(academic.isExample ? "示例数据" : "同步未完成 · 当前为离线数据")
                        .font(.caption.weight(.medium)).foregroundStyle(Color.muted)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12)
                }
                if exams && !weekMode {
                    ExamList(schedule: schedule, now: now).padding(.horizontal, 10).transition(.opacity)
                } else {
                    WeekControls(term: schedule.term, range: schedule.weekRange,
                                 marked: exams ? schedule.examWeeks : schedule.courseWeeks,
                                 week: binding, current: current)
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
                        WeekHeader(days: schedule.term.days(in: week), now: now, onSelectDay: exams ? nil : { day in
                            let rows = schedule.meetings(week: week, weekday: day)
                            if !rows.isEmpty { navigation.destination = .courses(rows) }
                        })
                    }
                }
                Text(schedule.term.label).font(.caption).foregroundStyle(Color.muted).padding(.vertical, 14)
            }
            .padding(.horizontal, 9).padding(.bottom, 14)
            .animation(.campus(reduceMotion), value: week)
            .animation(.campus(reduceMotion), value: exams)
            .animation(.campus(reduceMotion), value: weekMode)
        }
        .refreshable { if !academic.needsLogin { await academic.refresh() } }
        .simultaneousGesture(DragGesture(minimumDistance: 26).onEnded { value in
            guard !exams || weekMode, abs(value.translation.width) > 55,
                  abs(value.translation.width) > 2 * abs(value.translation.height) else { return }
            binding.wrappedValue += value.translation.width < 0 ? 1 : -1
        })
    }
}

struct StudyTabs: View {
    @Binding var exams: Bool
    @Namespace private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            tab("课表", isExam: false)
            tab("考试", isExam: true)
        }
        .campusFeedback(.selection, trigger: exams)
    }

    private func tab(_ title: String, isExam: Bool) -> some View {
        let selected = exams == isExam
        return Button {
            withAnimation(.campus(reduceMotion)) { exams = isExam }
        } label: {
            Text(title).font(.title3.bold())
                .foregroundStyle(selected ? Color.canvas : Color.muted)
                .padding(.horizontal, 22).frame(minHeight: 46)
                .background {
                    if selected { Capsule().fill(Color.ink).matchedGeometryEffect(id: "selected", in: selection) }
                }.contentShape(Capsule())
        }
        .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(isExam ? "showExams" : "showCourses")
    }
}

#if DEBUG
#Preview("学习") { NavigationStack { StudyPage() }.exampleEnvironment() }
#Preview("学习选项") {
    @Previewable @State var exams = false
    StudyTabs(exams: $exams)
}
#endif
