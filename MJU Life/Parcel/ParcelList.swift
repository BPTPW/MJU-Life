import SwiftUI

extension ParcelPlatform {
    var color: Color {
        switch self {
        case .cainiao: Color(red: 0.04, green: 0.36, blue: 0.95)
        case .duoduo: Color(red: 0.88, green: 0.09, blue: 0.12)
        case .sf: Color(red: 0.16, green: 0.19, blue: 0.23)
        case .ruyi: Color(red: 0.49, green: 0.23, blue: 0.72)
        }
    }

    var swatch: Swatch {
        switch self {
        case .cainiao: .blue
        case .duoduo: .pink
        case .sf: .slate
        case .ruyi: .purple
        }
    }
}

struct ParcelList: View {
    let store: ParcelStore
    let bind: () -> Void
    @State private var detail: Parcel?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 13) {
                if store.accounts.isEmpty {
                    ContentUnavailableView {
                        Label("还没有绑定账号", systemImage: "shippingbox")
                    } description: {
                        Text("绑定驿站账号后，就能在这里查看待取包裹。")
                    } actions: {
                        Button("去绑定", action: bind).buttonStyle(.glassProminent)
                    }.padding(.top, 64)
                } else {
                    if store.refreshing { ProgressView("正在查询待取包裹…").font(.footnote) }
                    ForEach(ParcelPlatform.allCases) { platform in
                        if let error = store.problems[platform] {
                            Notice(
                                text: "\(platform.rawValue) · \(error)",
                                symbol: "exclamationmark.triangle"
                            )
                        }
                    }
                    if store.parcels.isEmpty && !store.refreshing && !store.needsRefresh {
                        if store.problems.isEmpty {
                            ContentUnavailableView("暂无待取包裹", systemImage: "shippingbox",
                                                   description: Text("下拉可刷新取件码。")).padding(.top, 64)
                        } else {
                            Button("重新加载") { Task { await store.refresh() } }.buttonStyle(.glass)
                        }
                    }
                    ForEach(store.parcels) { item in
                        Button { detail = item } label: { ParcelCard(item: item) }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("parcel-" + item.platform.rawValue)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .refreshable { await store.refresh() }
        .task { await store.refresh(onEntry: true) }
        .campusFeedback(.selection, trigger: detail?.id)
        .sheet(item: $detail) { item in
            NavigationStack { ParcelDetail(item: item) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

struct ParcelCard: View {
    let item: Parcel

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label(item.courier.isEmpty ? item.platform.rawValue : item.courier,
                      systemImage: "shippingbox.fill")
                    .font(.subheadline.bold())
                    .foregroundStyle(item.platform.swatch.ink)
                Spacer(minLength: 8)
                if !item.arrived.isEmpty {
                    Text(item.arrived).font(.caption).foregroundStyle(Color.muted)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(Color.muted)
            }
            Text(item.code.isEmpty ? "暂无取件码" : item.code)
                .font(.system(size: item.code.isEmpty ? 24 : 36, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .privacySensitive()
            Label(item.stationLabel, systemImage: "mappin.and.ellipse")
                .font(.subheadline)
                .foregroundStyle(Color.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .campusCard(item.platform.swatch.fill)
        .contentShape(.rect)
    }
}

struct ParcelDetail: View {
    let item: Parcel
    @Environment(\.dismiss) private var dismiss
    @State private var photo: UIImage?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if !item.code.isEmpty {
                    VStack(spacing: 5) {
                        Text("取件码").font(.subheadline)
                        Text(item.code)
                            .font(.system(size: 42, weight: .bold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .foregroundStyle(item.platform.swatch.ink)
                    .campusCard(item.platform.swatch.fill)
                }
                Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 14) {
                    row("运单号", item.tracking)
                    row("快递公司", item.courier)
                    row("驿站名称", item.station)
                    row("驿站地址", item.address)
                    row("入站时间", item.arrived)
                    row("物品", item.goods)
                    row("来源", item.platform.rawValue)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .campusCard()
                if let photo {
                    Image(uiImage: photo)
                        .resizable()
                        .scaledToFit()
                        .clipShape(.rect(cornerRadius: 18))
                        .accessibilityLabel("包裹图片")
                }
            }
            .padding(18)
            .privacySensitive()
        }
        .scrollDismissesKeyboard(.immediately)
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .navigationTitle("取件详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .accessibilityIdentifier("closeParcelDetail")
            }
        }
        .task(id: item.image) { await loadPhoto() }
    }

    @ViewBuilder private func row(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            GridRow(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(Color.muted).fixedSize()
                Text(value).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }.font(.subheadline)
        }
    }

    private func loadPhoto() async {
        if item.image.hasPrefix("data:image"), let data = ParcelClient.decodeImage(item.image) {
            photo = UIImage(data: data)
            return
        }
        var path = item.image
        if path.hasPrefix("//") { path = "https:" + path }
        if path.hasPrefix("http://") { path = "https://" + path.dropFirst(7) }
        guard let url = URL(string: path), url.scheme == "https",
              let response = try? await PrivateSession().send(URLRequest(url: url)),
              response.status == 200, response.body.count <= 5_000_000 else { return }
        photo = UIImage(data: response.body)
    }
}

#if DEBUG
    #Preview("待取包裹") { ParcelList(store: .example()) {} }
    #Preview("包裹卡片") { ParcelCard(item: ParcelStore.example().parcels[0]).padding() }
    #Preview("取件详情") { NavigationStack { ParcelDetail(item: ParcelStore.example().parcels[0]) } }
#endif
