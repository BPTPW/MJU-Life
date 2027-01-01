import SwiftUI

struct GradeList: View {
    let term: Term
    @Environment(AcademicStore.self) private var academic

    @State private var selection: Grade?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text(term.label).font(.subheadline).foregroundStyle(Color.muted)
                if let error = academic.gradeError {
                    Notice(text: error + " 下拉重试。", symbol: "exclamationmark.triangle")
                }
                if let rows = academic.grades {
                    if rows.isEmpty { ContentUnavailableView("暂无成绩", systemImage: "doc.text") }
                    ForEach(rows.enumerated(), id: \.offset) { index, grade in
                        Button {
                            selection = grade
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(grade.title).font(.headline)
                                    Text(
                                        [grade.code, grade.category, grade.assessment]
                                            .filter { !$0.isEmpty }
                                            .joined(separator: " · ")
                                    )
                                    Text(
                                        "学分 \(grade.credits.isEmpty ? "—" : grade.credits)   绩点 \(grade.points.isEmpty ? "—" : grade.points)"
                                    )
                                }
                                .font(.subheadline)
                                Spacer()
                                Text(grade.score.isEmpty ? "待公布" : grade.score)
                                    .font(.title2.bold())
                                    .foregroundStyle(Color.cobalt)
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(Color.muted)
                            }
                            .padding(18)
                            .campusCard()
                            .contentShape(.rect)
                        }
                        .multilineTextAlignment(.leading)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("grade-\(index)")
                    }
                } else if academic.isExample {
                    Text("示例未包含成绩")
                }
            }.padding(18)
        }
        .refreshable { await academic.updates.refreshGrades(academic, source: .grades) }
        .sheet(item: $selection) { grade in
            NavigationStack { GradeDetail(grade: grade, term: term) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .campusFeedback(.selection, trigger: selection)
        .task(id: term.id) { await academic.updates.refreshGrades(academic, source: .openGrades) }
    }
}

#if DEBUG
    #Preview { GradeList(term: .current()).exampleEnvironment() }
#endif
