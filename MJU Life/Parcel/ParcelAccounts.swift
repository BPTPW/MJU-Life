import SwiftUI

struct ParcelAccounts: View {
    let store: ParcelStore
    @State private var login: ParcelPlatform?
    @State private var removing: ParcelPlatform?
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(spacing: 0) {
                    ForEach(ParcelPlatform.allCases) { platform in
                        if platform != .cainiao { Divider().padding(.leading, 74) }
                        Button {
                            if store.accounts[platform] == nil { login = platform }
                            else { removing = platform }
                        } label: {
                            HStack(spacing: 12) {
                                IconTile(name: "shippingbox.fill", swatch: platform.swatch)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(platform.rawValue).font(.headline)
                                    Text(platform.accountName + "账号")
                                        .font(.footnote)
                                        .foregroundStyle(Color.muted)
                                }
                                Spacer(minLength: 0)
                                Text(store.accounts[platform]?.preview ?? "未绑定")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(Color.muted)
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .foregroundStyle(Color.muted)
                            }
                            .padding(16)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bind-" + platform.rawValue)
                    }
                }
                .campusCard()
                .disabled(saving)
                Notice(text: "每个平台可绑定一个账号。轻点已绑定的账号可重新登录或解除绑定。")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
        .sheet(item: $login) { platform in
            NavigationStack { ParcelLogin(platform: platform, store: store) }
                .presentationDragIndicator(.visible)
        }
        .confirmationDialog("管理绑定", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { platform in
            Button("重新登录") { login = platform }
            Button("解除绑定", role: .destructive) {
                saving = true
                Task {
                    defer { saving = false }
                    do { try await store.update(platform, account: nil) }
                    catch { store.storageError = "解除绑定失败，请稍后重试。" }
                }
            }.accessibilityIdentifier("unbindParcel")
            Button("取消", role: .cancel) {}
        } message: { platform in
            Text("解除绑定后，将从本机移除\(platform.accountName)登录信息。")
        }
    }
}

#if DEBUG
    #Preview("账号绑定") { ParcelAccounts(store: .example()) }
#endif
