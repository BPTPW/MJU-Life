import SwiftUI

struct EventCard: View {
    let event: CampusEvent
    let now: Date
    @Environment(CampusNavigation.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var active: Bool { event.ongoing(now) }
    private var accent: Swatch {
        switch event.source {
        case .lesson: .blue
        case .exam: .amber
        case .laundry: .mint
        }
    }

    private var extra: String {
        switch event.source {
        case let .lesson(course): course.slot?.periodText ?? ""
        case let .exam(exam): exam.method
        case .laundry: ""
        }
    }

    var body: some View {
        Button { navigation.show(event) } label: {
            if active { running } else { upcoming }
        }
        .buttonStyle(.plain)
        .animation(.campus(reduceMotion), value: active)
        .accessibilityElement(children: .combine)
        .accessibilityHint("查看详情")
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label(event.category + "进行中", systemImage: event.symbol)
                    .font(.subheadline.bold())
                Spacer()
                if !extra.isEmpty { Text(extra).font(.subheadline.weight(.medium)) }
                Image(systemName: "chevron.right").font(.caption.bold()).opacity(0.75)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(event.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                if !event.location.isEmpty {
                    Label(event.location, systemImage: "mappin.and.ellipse")
                        .font(.subheadline)
                        .opacity(0.95)
                }
            }
            VStack(spacing: 9) {
                let layout = typeSize
                    .isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                    AnyLayout(HStackLayout(alignment: .firstTextBaseline))
                layout {
                    Text(event.interval.timeText)
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("剩余").font(.caption)
                        CountdownText(to: event.interval.end).font(.system(
                            .title2,
                            design: .rounded,
                            weight: .bold
                        ))
                    }
                }
                let start = navigation.systemTime(for: event.interval.start)
                let end = navigation.systemTime(for: event.interval.end)
                ProgressView(timerInterval: start ... end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: { EmptyView() }
                    .tint(Color.sun)
                    .environment(\.colorScheme, .dark)
            }
        }
        .foregroundStyle(.white)
        .padding(21)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [Color.brand, Color(red: 0.12, green: 0.24, blue: 0.72)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 25))
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                IconTile(name: event.symbol, swatch: accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(event.title).font(.headline).foregroundStyle(Color.ink)
                    Text([event.category, extra, event.location]
                        .filter { !$0.isEmpty }
                        .joined(separator: " · "))
                        .font(.subheadline)
                        .foregroundStyle(Color.muted)
                }
                Spacer(minLength: 2)
                Image(systemName: "chevron.right")
                    .foregroundStyle(Color.muted)
                    .font(.caption.bold())
            }
            Divider()
            let layout = typeSize
                .isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) :
                AnyLayout(HStackLayout())
            layout {
                Text(event.interval.timeText)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.ink)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 6) }
                HStack(spacing: 6) {
                    Text("距开始").font(.caption)
                    CountdownText(to: event.interval.start).font(.system(
                        .subheadline,
                        design: .rounded,
                        weight: .bold
                    ))
                }.foregroundStyle(Color.cobalt)
            }
        }
        .padding(18)
        .campusCard()
    }
}

#if DEBUG
    #Preview {
        VStack {
            ForEach(ActivityPlanner.today(
                ActivityPlanner
                    .events(schedule: Examples.schedule(), laundry: [Examples.run], now: .now),
                now: .now
            )
            .prefix(3)) { event in
                EventCard(event: event, now: .now)
            }
        }
        .padding()
        .background(Color.canvas)
        .exampleEnvironment()
    }
#endif
