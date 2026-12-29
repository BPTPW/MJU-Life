import SwiftUI

struct TermView: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.dismiss) private var dismiss
    @State private var term: Term
    @State private var failures = 0

    init(term: Term) { _term = State(initialValue: term) }

    private var years: [Int] {
        let current = Term.current(at: navigation.now).year
        return academic.options?.years ?? Array((current - 5) ... (current + 1)).reversed()
    }

    private var allowed: ClosedRange<Date> {
        CampusCalendar.date(term.year, 1, 1)! ... CampusCalendar.date(term.year + 1, 12, 31)!
    }

    var body: some View {
        Form {
            Section {
                Picker("学年", selection: Binding(get: { term.year }, set: { year in
                    term = academic.term(year: year, semester: term.semester)
                })) {
                    ForEach(years, id: \.self) { year in
                        Text(verbatim: "\(year)–\(year + 1)").tag(year)
                    }
                }
                Picker("学期", selection: Binding(get: { term.semester }, set: { semester in
                    term = academic.term(year: term.year, semester: semester)
                })) {
                    ForEach(academic.options?.semesters ?? Semester.allCases) {
                        Text($0.title).tag($0)
                    }
                }
            }
            Section {
                DatePicker("开学日期", selection: $term.start, in: allowed, displayedComponents: .date)
                LabeledContent(
                    "第一周周一",
                    value: CampusCalendar.dayLabel(term.firstMonday, year: true)
                )
            } footer: {
                Text("请对照校历确认日期。周次从开学当周的周一算起，课表与考试均使用北京时间。")
            }
            if let error = academic
                .message { Notice(text: error, symbol: "exclamationmark.circle") }
            Button {
                Task {
                    if await academic.refresh(term: term) { dismiss() }
                    else { failures += 1 }
                }
            } label: {
                HStack {
                    if academic.busy { ProgressView() }
                    Text(academic.busy ? "正在同步…" : "应用并同步").bold()
                }.frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("applyTerm")
        }
        .scrollContentBackground(.hidden)
        .background(Color.canvas)
        .navigationTitle("学期与周次")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(academic.busy || academic.isExample)
        .interactiveDismissDisabled(academic.busy)
        .campusFeedback(.selection, trigger: term.id)
        .campusFeedback(.error, trigger: failures)
    }
}

#if DEBUG
    #Preview { NavigationStack { TermView(term: .current()) }.exampleEnvironment(signedIn: false) }
#endif
