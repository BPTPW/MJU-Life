import SwiftUI

struct ExamList: View {
    let schedule: AcademicSchedule
    let now: Date
    @Environment(CampusNavigation.self) private var navigation

    var body: some View {
        let next = schedule.nextExam(at: now)
        LazyVStack(alignment: .leading, spacing: 14) {
            if schedule.exams.isEmpty {
                ContentUnavailableView("暂无考试安排", systemImage: "calendar.badge.checkmark")
                    .padding(.top, 25)
            }
            ForEach(Array(schedule.exams.enumerated()), id: \.element.id) { index, exam in
                Button { navigation.destination = .exam(exam) } label: {
                    ExamTicket(exam: exam, index: index, now: now, next: exam.id == next?.id)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("exam-\(index)")
            }
        }
    }
}

struct ExamCountdown: View {
    let exam: Exam
    let span: DateInterval
    let now: Date

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 5) {
                Text(span.isOngoing(at: now) ? "考试剩余" : "距下一场考试")
                    .font(.caption.weight(.medium))
                    .opacity(0.86)
                Text(exam.title).font(.headline).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            CountdownText(to: now < span.start ? span.start : span.end, showsDays: true)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .layoutPriority(1)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .foregroundStyle(.white)
        .background(Color(red: 0.095, green: 0.15, blue: 0.28), in: .rect(cornerRadius: 19))
    }
}

struct ExamTicket: View {
    let exam: Exam
    let index: Int
    let now: Date
    let next: Bool

    private var live: Bool { exam.interval?.isOngoing(at: now) == true }
    private var past: Bool { (exam.interval?.end ?? .distantFuture) <= now }
    private var swatch: Swatch { past ? .slate : Swatch.palette[index % 6] }
    private var seat: String { exam.seat.isEmpty ? "" : "\(exam.seat) 号座" }

    var body: some View {
        HStack(spacing: 0) {
            Color.clear
                .frame(width: 78)
                .overlay {
                    if let date = exam.interval?.start {
                        VStack(spacing: 3) {
                            Text("\(CampusCalendar.calendar.component(.month, from: date)) 月")
                            Text(verbatim: String(
                                format: "%02d",
                                CampusCalendar.calendar.component(.day, from: date)
                            ))
                            .font(.system(size: 34, weight: .bold, design: .rounded))
                            Text(CampusCalendar.weekdayLabel(date))
                        }
                        .font(.caption.bold())
                    } else { Text("待定").font(.headline) }
                }
                .foregroundStyle(live ? .white : swatch.ink)
                .background(live ? Color.black.opacity(0.08) : swatch.fill)
                .overlay(alignment: .trailing) {
                    GeometryReader { geometry in
                        Path { path in
                            path.move(to: CGPoint(x: geometry.size.width, y: 0))
                            path.addLine(to: CGPoint(
                                x: geometry.size.width,
                                y: geometry.size.height
                            ))
                        }.stroke(
                            (live ? Color.white : Color.ink).opacity(0.22),
                            style: StrokeStyle(lineWidth: 1.2, dash: [4, 4])
                        )
                    }
                    VStack {
                        Circle().fill(Color.canvas).frame(width: 14, height: 14).offset(x: 7, y: -7)
                        Spacer()
                        Circle().fill(Color.canvas).frame(width: 14, height: 14).offset(x: 7, y: 7)
                    }
                }
            VStack(alignment: .leading, spacing: 9) {
                if live || next || past {
                    Text(live ? "进行中" : (past ? "已结束" : "下一场"))
                        .font(.caption2.bold())
                        .foregroundStyle(live ? Color
                            .black : (past ? Color.muted : Swatch.blue.ink))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(
                            live ? Color.sun : (past ? Swatch.slate.fill : Swatch.blue.fill),
                            in: .rect(cornerRadius: 7)
                        )
                }
                Text(exam.title)
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(live ? .white : past ? Color.muted : Color.ink)
                let time = exam.interval?
                    .timeText ?? (exam.timeText.isEmpty ? "时间待定" : exam.timeText)
                Label(
                    [time, exam.method].filter { !$0.isEmpty }.joined(separator: " · "),
                    systemImage: "clock"
                )
                .monospacedDigit()
                Label(
                    [exam.location.isEmpty ? "考场待定" : exam.location, seat]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "),
                    systemImage: "mappin.and.ellipse"
                )
            }
            .font(.subheadline)
            .foregroundStyle(live ? .white : Color.muted)
            .frame(maxWidth: .infinity, minHeight: 82, alignment: .leading)
            .padding(.vertical, 17)
            .padding(.horizontal, 16)
        }
        .fixedSize(horizontal: false, vertical: true)
        .background(live ? Color.brand : Color.paper)
        .clipShape(.rect(cornerRadius: 20))
        .shadow(color: .black.opacity(0.045), radius: 6, y: 3)
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
    #Preview("考试列表") {
        ScrollView { ExamList(schedule: Examples.schedule(), now: .now) }
            .padding()
            .background(Color.canvas)
            .exampleEnvironment()
    }

    #Preview("考试票") {
        ExamTicket(exam: Examples.schedule().exams[0], index: 0, now: .now, next: true)
            .padding()
            .background(Color.canvas)
    }
#endif
