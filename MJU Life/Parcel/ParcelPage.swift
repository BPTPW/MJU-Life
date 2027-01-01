import SwiftUI

struct ParcelPage: View {
    @State var store: ParcelStore
    @State private var loadFailed = false
    @State private var tab = "取件码"
    @State private var selected = ParcelPlatform.cainiao

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                CampusTabs(labels: ["取件码", "身份码", "账号绑定"], value: $tab)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
            }.scrollIndicators(.hidden)
            if !store.loaded {
                Spacer()
                if store.storageError != nil || loadFailed {
                    Button("重新读取账号") { Task { await store.load() } }
                } else { ProgressView() }
                Spacer()
            } else {
                switch tab {
                case "身份码":
                    ParcelIdentityView(store: store, bind: { tab = "账号绑定" }, selected: $selected)
                case "账号绑定": ParcelAccounts(store: store)
                default: ParcelList(store: store) { tab = "账号绑定" }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.ink)
        .background(Color.canvas)
        .navigationTitle("快递取件")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            #if DEBUG
                if store.ephemeral {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("示例").font(.caption).foregroundStyle(Color.muted)
                    }
                }
            #endif
        }
        .task { await store.load(); loadFailed = !store.loaded }
        .alert("快递取件", isPresented: Binding(get: { store.storageError != nil },
                                            set: { if !$0 { store.storageError = nil } }))
        {
            Button("好") {}
        } message: { Text(store.storageError ?? "") }
    }
}

#if DEBUG
    #Preview("快递取件") { NavigationStack { ParcelPage(store: .example()) } }
    #Preview("未绑定") { NavigationStack { ParcelPage(store: ParcelStore(ephemeral: true)) } }
#endif
