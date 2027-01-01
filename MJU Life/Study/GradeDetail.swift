import SwiftUI

struct GradeDetail: View {
    let grade: Grade
    let term: Term
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(grade.title).font(.title3.bold())
                        Text(term.label).font(.footnote)
                    }
                    Spacer()
                    Text(grade.score.isEmpty ? "待公布" : grade.score)
                        .font(.title.bold())
                        .monospacedDigit()
                }
                .padding(18)
                .foregroundStyle(Swatch.blue.ink)
                .campusCard(Swatch.blue.fill)
                VStack(spacing: 14) {
                    entry("课程代码", grade.code)
                    entry("学分", grade.credits)
                    entry("绩点", grade.points)
                    entry("课程性质", grade.category)
                    entry("考核方式", grade.assessment)
                    ForEach(grade.details ?? [], id: \.label) { entry($0.label, $0.value) }
                }
                .padding(18)
                .campusCard()
            }.padding(18)
        }
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .navigationTitle("成绩详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .accessibilityIdentifier("dismissGrade")
            }
        }
    }

    @ViewBuilder private func entry(_ name: String, _ value: String) -> some View {
        if !value.isEmpty {
            LabeledContent(name) {
                Text(value).multilineTextAlignment(.trailing).textSelection(.enabled)
            }
        }
    }
}

#if DEBUG
    #Preview {
        NavigationStack {
            GradeDetail(
                grade: try! Grade(["kcmc": "大学英语", "cj": "优秀", "xf": 3, "jsxm": "李老师", "jd": 4]),
                term: .current()
            )
        }
    }
#endif
