import SwiftUI

struct MessageList: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(LifeStore.self) private var life
    @State private var selected = "全部"
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        let inbox = academic.inbox
        let rows = inbox.messages.filter { selected == "全部" || $0.category.rawValue == selected }
        let tabs = CampusTabs(
            labels: ["全部"] + CampusMessage.Category.allCases.map(\.rawValue), value: $selected)
        VStack(spacing: 4) {
            ViewThatFits {
                tabs.fixedSize()
                ScrollView(.horizontal) { tabs }.scrollIndicators(.hidden)
            }.padding(.horizontal, 12)
            ScrollView {
                LazyVStack(spacing: 12) {
                    if let error = inbox.error ?? academic.updates.failure {
                        Notice(text: error, symbol: "exclamationmark.triangle")
                    }
                    if rows.isEmpty {
                        ContentUnavailableView("暂无消息", systemImage: "tray", description: Text("下拉刷新校园数据"))
                    }
                    ForEach(rows) { item in
                        Button {
                            inbox.read(item.id)
                        } label: {
                            MessageCard(message: item)
                        }
                        .buttonStyle(.plain)
                    }
                }.padding(18).animation(.campus(reduce), value: selected)
            }
            .refreshable { await academic.updates.refresh(academic, life) }
        }
        .background(Color.canvas)
        .navigationTitle("消息")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button("全部已读") { inbox.read() }.disabled(inbox.unread == 0)
        }
    }
}

struct MessageCard: View {
    let message: CampusMessage

    private var swatch: Swatch {
        switch message.category {
        case .course: .blue
        case .exam: .purple
        case .student: .mint
        case .power: .amber
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(message.category.rawValue).font(.caption.bold())
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .foregroundStyle(swatch.ink).background(swatch.fill, in: Capsule())
                Spacer()
                if message.date != .distantPast {
                    Text(message.date, format: .dateTime.month().day().hour().minute())
                        .font(.caption).foregroundStyle(Color.muted)
                }
                if message.unread {
                    Circle().fill(.red).frame(width: 9, height: 9).accessibilityLabel("未读")
                }
            }
            Text(message.title).font(.headline).foregroundStyle(Color.ink)
            if !message.body.isEmpty {
                Text(message.body).font(.subheadline).foregroundStyle(Color.muted).lineSpacing(4)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(17).campusCard().contentShape(.rect)
    }
}

#if DEBUG
    #Preview { NavigationStack { MessageList() }.exampleEnvironment() }
    #Preview {
        MessageCard(message: CampusMessage(category: .power, title: "电量预警", body: "宿舍剩余 28 度，请及时充值。"))
            .padding()
    }
#endif
