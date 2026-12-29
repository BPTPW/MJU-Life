import SwiftUI

struct WeekControls: View {
    let term: Term
    let range: ClosedRange<Int>
    let marked: Set<Int>
    let current: Int
    @Binding var week: Int
    @State private var showingWeeks = false
    @ScaledMetric(relativeTo: .subheadline) private var centerWidth = 112.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let canReturn = range.contains(current) && week != current
        HStack(spacing: 2) {
            step(-1)
            Button {
                if canReturn { week = current }
                else { showingWeeks = true }
            } label: {
                VStack(spacing: 3) {
                    HStack(spacing: 5) {
                        Text(label(week))
                            .font(.subheadline.bold())
                            .contentTransition(reduceMotion ? .identity :
                                .numericText(value: Double(week)))
                        Image(systemName: canReturn ? "arrow.uturn.left" : "chevron.down")
                            .font(.caption2.bold())
                            .accessibilityHidden(true)
                    }
                    Text(dates(week))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(canReturn ? Swatch.blue.ink : Color.muted)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 4)
                .frame(minWidth: centerWidth, maxWidth: centerWidth, minHeight: 46)
                .contentShape(.rect)
            }
            .accessibilityHint(canReturn ? "返回本周" : "打开教学周选择")
            .accessibilityIdentifier("weekPicker")
            step(1)
        }
        .foregroundStyle(canReturn ? Swatch.blue.ink : Color.ink)
        .background(canReturn ? Swatch.blue.fill : .clear, in: Capsule())
        .buttonStyle(.plain)
        .animation(.campus(reduceMotion), value: week)
        .campusFeedback(.selection, trigger: week)
        .sheet(isPresented: $showingWeeks) {
            NavigationStack {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 98), spacing: 10)],
                            spacing: 10
                        ) {
                            ForEach(Array(range), id: \.self) { n in
                                Button {
                                    week = n
                                    showingWeeks = false
                                } label: {
                                    VStack(spacing: 6) {
                                        Text(label(n)).font(.subheadline.bold())
                                        Text(dates(n)).font(.caption.monospacedDigit())
                                    }
                                    .foregroundStyle(n == week ? .white : Color.ink)
                                    .frame(maxWidth: .infinity, minHeight: 72)
                                    .background(
                                        n == week ? Color.brand : .paper,
                                        in: .rect(cornerRadius: 15)
                                    )
                                    .overlay(alignment: .topTrailing) {
                                        if marked.contains(n) { Circle()
                                            .fill(Color.sun)
                                            .frame(
                                                width: 7,
                                                height: 7
                                            )
                                            .padding(7)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .id(n)
                                .accessibilityValue(marked.contains(n) ? "有安排" : "无安排")
                                .accessibilityIdentifier("week-\(n)")
                            }
                        }.padding(18)
                    }.onAppear { reader.scrollTo(week, anchor: .center) }
                }
                .navigationTitle("选择教学周")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭", systemImage: "xmark") { showingWeeks = false }
                    }
                }
                .background(Color.canvas)
            }.presentationDetents([.medium, .large])
        }
    }

    private func step(_ delta: Int) -> some View {
        let value = week + delta
        return Button { week = value } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.bold())
                .frame(width: 30, height: 46)
                .contentShape(.rect)
        }
        .disabled(!range.contains(value))
        .opacity(range.contains(value) ? 1 : 0.25)
        .accessibilityLabel(delta < 0 ? "上一周" : "下一周")
        .accessibilityIdentifier(delta < 0 ? "previousWeek" : "nextWeek")
    }

    private func label(_ number: Int) -> String { number <= 0 ? "开学前 \(1 - number) 周" :
        "第 \(number) 周"
    }

    private func dates(_ number: Int) -> String {
        let start = term.date(week: number)
        return CampusCalendar.shortDate(start) + " – " + CampusCalendar
            .shortDate(CampusCalendar.adding(days: 6, to: start))
    }
}

struct WeekHeader: View {
    static let axis: CGFloat = 42
    let days: [Date]
    let now: Date
    var onSelectDay: ((Int) -> Void)? = nil

    var body: some View {
        HStack(spacing: 0) {
            Text("日期")
                .font(.caption2.weight(.medium))
                .foregroundStyle(onSelectDay == nil ? Color.ink : Color.muted)
                .frame(width: Self.axis)
            ForEach(days.indices, id: \.self) { index in
                let date = days[index]
                let today = CampusCalendar.calendar.isDate(date, inSameDayAs: now)
                let label = VStack(spacing: 4) {
                    Text(CampusCalendar.weekdays[index]).font(.system(size: 12, weight: .semibold))
                    Text(CampusCalendar.shortDate(date))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(today ? .white :
                            (onSelectDay == nil ? Color.ink : Color.muted))
                }
                .foregroundStyle(today ? .white : Color.ink)
                .frame(maxWidth: .infinity, minHeight: 45)
                .background(today ? Color.brand : Color.clear, in: .rect(cornerRadius: 12))

                Group {
                    if let onSelectDay {
                        Button { onSelectDay(index + 1) } label: { label }
                            .buttonStyle(.plain)
                    } else {
                        label.accessibilityElement(children: .ignore)
                    }
                }
                .accessibilityLabel(
                    "\(CampusCalendar.dayLabel(date)) \(CampusCalendar.weekdayLabel(date))"
                )
            }
        }
        .padding(.vertical, 4)
        .background(Color.canvas)
    }
}

#if DEBUG
    #Preview("切换教学周") {
        @Previewable @State var week = 9
        WeekControls(term: .current(), range: 1 ... 22, marked: [1, 9], current: 9, week: $week)
    }

    #Preview("星期表头") { WeekHeader(days: Examples.schedule().term.days(in: 9), now: .now) }
#endif
