#if DEBUG
    import SwiftUI

    struct DebugCourseColors: View {
        let schedule: AcademicSchedule?
        @State private var title = ""
        @State private var teacher = ""
        @FocusState private var editingTeacher: Bool

        var body: some View {
            let course = Course(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                teacher: teacher.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            Form {
                Section {
                    LabeledContent("课程名称") {
                        TextField("例如高等数学", text: $title)
                            .multilineTextAlignment(.trailing)
                            .submitLabel(.next)
                            .onSubmit { editingTeacher = true }
                    }
                    LabeledContent("教师") {
                        TextField("可留空", text: $teacher)
                            .multilineTextAlignment(.trailing)
                            .focused($editingTeacher)
                            .submitLabel(.done)
                    }
                } header: {
                    Text("课程信息")
                } footer: {
                    Text(schedule == nil
                        ? "当前没有课表，按空课表预览。"
                        : "已有课程沿用原配色，新课程会避开已用颜色。预览不会修改课表。")
                }
                Section("配色预览") {
                    if course.title.isEmpty {
                        Text("输入课程名称后即可预览。").foregroundStyle(.secondary)
                    } else {
                        let swatch = previewColor(for: course)
                        HStack(spacing: 12) {
                            tile(course, swatch: swatch, scheme: .light)
                            tile(course, swatch: swatch, scheme: .dark)
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                    }
                }
            }
            .navigationTitle("课程配色预览")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
        }

        private func previewColor(for course: Course) -> Swatch {
            var copy = schedule ?? AcademicSchedule(term: .current(), fetchedAt: .now)
            // 先固定示例课表等尚未保存的配色，再模拟单独新增一门课。
            if copy.courseColors == nil { copy.assignCourseColors() }
            copy.courses.append(course)
            return copy.color(for: course)
        }

        private func tile(_ course: Course, swatch: Swatch, scheme: ColorScheme) -> some View {
            VStack(spacing: 10) {
                Text(scheme == .light ? "浅色" : "深色")
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.ink)
                CourseTile(block: CourseBlock(first: 1, last: 2, courses: [course]), swatch: swatch)
                    .frame(height: 136)
                    .clipShape(.rect(cornerRadius: 10))
            }
            .padding(12)
            .background(Color.paper, in: .rect(cornerRadius: 18))
            .environment(\.colorScheme, scheme)
        }
    }

    #Preview {
        NavigationStack { DebugCourseColors(schedule: Examples.schedule()) }
    }
#endif
