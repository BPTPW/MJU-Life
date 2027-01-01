import ActivityKit
import SwiftUI
import WidgetKit

@main
struct CampusLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CampusActivityAttributes.self) { context in
            LockScreenEvent(
                state: context.state,
                expired: context.isStale && context.state.end <= Date()
            )
            .activityBackgroundTint(Color.liveActivityBackground)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let state = context.state
            let expired = context.isStale && state.end <= Date()
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(state.category, systemImage: state.symbol)
                        .font(.headline)
                        .foregroundStyle(Color.yellow)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    LiveClock(state: state, expired: expired)
                        .font(.headline.monospacedDigit())
                        .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(state.title).font(.headline).lineLimit(1)
                        Text([state.timeText, state.location]
                            .filter { !$0.isEmpty }
                            .joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 5)
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: state.symbol).foregroundStyle(Color.yellow)
            } compactTrailing: {
                LiveClock(state: state, expired: expired)
                    .font(.caption.monospacedDigit().bold())
                    .frame(width: 55)
            } minimal: {
                Image(systemName: expired ? "checkmark" : state.symbol)
                    .foregroundStyle(Color.yellow)
            }
            .keylineTint(Color.blue)
        }
    }
}

struct LiveClock: View {
    let state: CampusActivityAttributes.ContentState
    let expired: Bool

    var body: some View {
        if expired {
            Text("已结束")
        } else {
            let upcoming = Date() < state.start
            let end = upcoming ? state.start : state.end
            let start = upcoming ? state.start.addingTimeInterval(-1800) : state.start
            Text(timerInterval: start ... end, countsDown: true, showsHours: true)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .multilineTextAlignment(.trailing)
                .contentTransition(.numericText(countsDown: true))
        }
    }
}

struct LockScreenEvent: View {
    let state: CampusActivityAttributes.ContentState
    let expired: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Label(state.category, systemImage: state.symbol)
                    .font(.subheadline.bold())
                    .foregroundStyle(.yellow)
                Spacer()
                if !expired { Text(Date() < state.start ? "距开始" : "剩余").font(.caption) }
                LiveClock(state: state, expired: expired)
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .frame(
                        maxWidth: 96,
                        alignment: .trailing
                    )
            }
            Text(state.title).font(.headline).lineLimit(1)
            Text([state.timeText, state.location].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.subheadline)
                .lineLimit(1)
                .foregroundStyle(.white.opacity(0.85))
            if !expired {
                ProgressView(timerInterval: state.start ... state.end, countsDown: false) {
                    EmptyView()
                } currentValueLabel: { EmptyView() }.tint(.yellow)
            }
        }
        .foregroundStyle(.white)
        .padding(17)
    }
}

#if DEBUG
    extension CampusActivityAttributes.ContentState {
        static let sample = Self(title: "数据结构", category: "考试", symbol: "pencil.and.list.clipboard",
                                 location: "1B307 · 15 号座", start: .now.addingTimeInterval(600),
                                 end: .now.addingTimeInterval(6000))
    }

    #Preview("锁屏", as: .content, using: CampusActivityAttributes()) {
        CampusLive()
    } contentStates: {
        CampusActivityAttributes.ContentState.sample
    }

    #Preview("灵动岛", as: .dynamicIsland(.expanded), using: CampusActivityAttributes()) {
        CampusLive()
    } contentStates: {
        CampusActivityAttributes.ContentState.sample
    }

    #Preview("倒计时") { LiveClock(state: .sample, expired: false) }
    #Preview("活动") { LockScreenEvent(state: .sample, expired: false).background(Color.indigo) }
#endif
