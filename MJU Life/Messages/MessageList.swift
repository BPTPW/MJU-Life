import SwiftUI

struct MessageList: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(LifeStore.self) private var life
    @State private var highlighted: Set<String> = []
    @State private var visible = false
    @State private var selected = "全部"
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let inbox = academic.inbox
        let rows = inbox.messages.filter { selected == "全部" || $0.category.rawValue == selected }
        let tabs = CampusTabs(
            labels: ["全部"] + CampusMessage.Category.allCases.map(\.rawValue), value: $selected
        )
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                tabs.fixedSize()
                ScrollView(.horizontal) { tabs }.scrollIndicators(.hidden)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let error = inbox.error ?? academic.updates.failure {
                        Notice(text: error, symbol: "exclamationmark.triangle")
                    }
                    if rows.isEmpty {
                        ContentUnavailableView(
                            "暂无消息",
                            systemImage: "tray",
                            description: Text("下拉刷新校园数据")
                        )
                    }
                    ForEach(rows) { item in
                        MessageCard(message: item, highlighted: highlighted.contains(item.id))
                    }
                }
                .padding(18)
                .animation(.campus(reduce), value: selected)
            }
            .refreshable { await academic.updates.refresh(academic, life, source: .messages) }
        }
        .background(Color.canvas)
        .navigationTitle("消息")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            visible = true
            acknowledge(inbox)
        }
        .onChange(of: inbox.unread) {
            if visible { acknowledge(inbox) }
        }
        .onDisappear {
            visible = false
            highlighted.removeAll()
        }
    }

    private func acknowledge(_ inbox: Inbox) {
        highlighted.formUnion(inbox.markAllRead())
    }
}

struct MessageCard: View {
    let message: CampusMessage
    var highlighted = false

    private var swatch: Swatch {
        switch message.category {
        case .course: .blue
        case .exam: .purple
        case .grade: .pink
        case .student: .mint
        case .power: .amber
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(message.category.rawValue)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .foregroundStyle(swatch.ink)
                    .background(swatch.fill, in: Capsule())
                Spacer()
                if message.date != .distantPast {
                    Text(message.date, format: .dateTime.month().day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(Color.muted)
                }
                if highlighted || message.unread {
                    Circle()
                        .fill(.red)
                        .frame(width: 9, height: 9)
                        .accessibilityLabel("新消息")
                        .accessibilityIdentifier("newMessageDot")
                }
            }
            Text(message.title).font(.headline).foregroundStyle(Color.ink)
            if !message.body.isEmpty {
                Text(message.body).font(.subheadline).foregroundStyle(Color.muted).lineSpacing(4)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(17)
        .campusCard()
        .contentShape(.rect)
    }
}

#if DEBUG
    #Preview { NavigationStack { MessageList() }.exampleEnvironment() }
    #Preview {
        MessageCard(message: CampusMessage(
            category: .power,
            title: "电量预警",
            body: "宿舍剩余 28 度，请及时充值。"
        ))
        .padding()
    }
#endif
