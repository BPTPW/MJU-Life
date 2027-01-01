#if DEBUG
    import SwiftUI

    struct RefreshHistoryPage: View {
        let history: RefreshHistory
        @State private var selected: RefreshRecord?

        var body: some View {
            List {
                if history.saveFailed { Text("刷新记录未能保存到本机").foregroundStyle(.red) }
                Section {
                    ForEach(history.records) { record in
                        Button {
                            selected = record
                        } label: {
                            HStack(spacing: 12) {
                                Image(
                                    systemName: record.source
                                        .manual ? "hand.tap" : "clock.arrow.circlepath"
                                )
                                .foregroundStyle(Color.cobalt)
                                .frame(width: 24)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(record.title).font(.headline)
                                    Text(
                                        record.started,
                                        format: .dateTime.month().day().hour().minute().second()
                                    )
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Color.muted)
                                }
                                Spacer()
                                Text(record.status).font(.subheadline).foregroundStyle(Color.muted)
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(
                                        Color.muted
                                    )
                            }
                            .padding(.vertical, 4)
                            .contentShape(.rect)
                        }.buttonStyle(.plain)
                    }
                } footer: {
                    if !history.records.isEmpty { Text("本机保留最近 100 次同步，时间以系统时钟为准。") }
                }
            }
            .overlay {
                if history.records.isEmpty {
                    ContentUnavailableView("暂无刷新记录", systemImage: "clock.arrow.circlepath")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
            .navigationTitle("刷新记录")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $selected) { initial in
                NavigationStack {
                    RefreshRecordDetail(history: history, initial: initial)
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private struct RefreshRecordDetail: View {
        let history: RefreshHistory
        let initial: RefreshRecord
        @Environment(\.dismiss) private var dismiss

        var body: some View {
            let record = history.records.first { $0.id == initial.id } ?? initial
            List {
                Section {
                    LabeledContent("同步方式", value: record.title)
                    LabeledContent("触发来源", value: record.source.rawValue)
                    LabeledContent(
                        "触发时间",
                        value: record.started.formatted(date: .numeric, time: .standard)
                    )
                    if let end = record.ended {
                        LabeledContent(
                            "完成时间",
                            value: end.formatted(date: .numeric, time: .standard)
                        )
                        let duration = max(0, end.timeIntervalSince(record.started))
                        LabeledContent(
                            "耗时",
                            value: duration
                                .formatted(.number.precision(.fractionLength(2))) + " 秒"
                        )
                    }
                    LabeledContent("状态", value: record.status)
                }
                if !record.results.isEmpty {
                    Section("同步详情") {
                        ForEach(record.results.keys.sorted(), id: \.self) { name in
                            LabeledContent(name, value: record.results[name]?.rawValue ?? "")
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
            .navigationTitle("刷新详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    #Preview { NavigationStack { RefreshHistoryPage(history: RefreshHistory()) } }
    #Preview {
        NavigationStack {
            RefreshRecordDetail(
                history: RefreshHistory(),
                initial: RefreshRecord(source: .settings)
            )
        }
    }
#endif
