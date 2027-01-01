import SwiftUI

struct ParcelLogin: View {
    let platform: ParcelPlatform
    let store: ParcelStore
    @Environment(\.dismiss) private var dismiss
    @State private var phone = ""
    @State private var sms = ""
    @State private var captcha = ""
    @State private var random = ""
    @State private var picture: UIImage?
    @State private var sentTo = ""
    @State private var cooldown = 0
    @State private var busy = false
    @State private var error: String?
    @State private var challenge = false
    @State private var webFailed = false
    @State private var api = ParcelClient()
    @State private var duoduo = DuoduoClient()
    @FocusState private var focus: Field?
    private enum Field { case phone, captcha, sms }

    var body: some View {
        Group {
            if platform == .cainiao && !store.ephemeral {
                if webFailed {
                    ContentUnavailableView {
                        Label("无法打开淘宝登录页", systemImage: "wifi.exclamationmark")
                    } actions: {
                        Button("重新加载") { webFailed = false }
                    }
                } else {
                    VStack {
                        Text("登录淘宝后，将绑定该账号的菜鸟驿站。")
                            .font(.footnote)
                            .foregroundStyle(Color.muted)
                        if let error { Text(error).foregroundStyle(.red) }
                        ParcelWebLogin(taobao: true) { result in
                            if case let .taobao(account) = result {
                                perform { try await save(account) }
                            } else { webFailed = true }
                        }
                    }
                }
            } else {
                form
            }
        }
        .background(Color.canvas)
        .foregroundStyle(Color.ink)
        .navigationTitle("绑定\(platform.accountName)账号")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("关闭", systemImage: "xmark") { dismiss() }
                    .accessibilityIdentifier("closeParcelLogin")
                    .disabled(busy)
            }
        }
        .interactiveDismissDisabled(busy)
        .sheet(isPresented: $challenge) {
            NavigationStack {
                ParcelWebLogin(taobao: false) { result in
                    challenge = false
                    if case let .captcha(values) = result {
                        send(validation: values)
                    } else { error = "未完成安全验证，请重试。" }
                }
                .navigationTitle("安全验证")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { challenge = false }
                    }
                }
            }
        }
        .task {
            guard platform == .ruyi, !store.ephemeral else { return }
            do { try await reloadCaptcha() }
            catch { self.error = ParcelFailure.message(error) }
        }
        .task(id: cooldown) {
            guard cooldown > 0 else { return }
            do { try await Task.sleep(for: .seconds(1)); cooldown -= 1 } catch {}
        }
    }

    private var form: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 10) {
                    IconTile(name: "shippingbox.fill", swatch: platform.swatch, size: 58)
                    Text(platform.rawValue).font(.title2.bold())
                    Text(store.ephemeral ? "示例模式下不会发送短信" : "请使用收件手机号登录")
                        .font(.subheadline)
                        .foregroundStyle(Color.muted)
                }.padding(.vertical, 10)
                field {
                    TextField("手机号", text: $phone)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                        .focused($focus, equals: .phone)
                        .onChange(of: phone) { sms = "" }
                        .accessibilityIdentifier("parcelPhone")
                    if !phone.isEmpty {
                        Button("清空手机号", systemImage: "xmark.circle.fill") { phone = "" }
                            .labelStyle(.iconOnly)
                            .foregroundStyle(Color.muted)
                    }
                }
                if platform == .ruyi {
                    field {
                        TextField("图形验证码", text: $captcha)
                            .focused($focus, equals: .captcha)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button {
                            perform { try await reloadCaptcha() }
                        } label: {
                            if let picture {
                                Image(uiImage: picture).resizable().scaledToFit().frame(
                                    width: 104,
                                    height: 38
                                )
                            } else { Text(store.ephemeral ? "K 2 4 M" : "获取图片").font(.headline) }
                        }
                        .accessibilityLabel("更换图形验证码")
                        .disabled(store.ephemeral)
                    }
                }
                field {
                    TextField("短信验证码", text: $sms)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                        .focused($focus, equals: .sms)
                    Button(cooldown > 0 ? "\(cooldown) 秒" : (sentTo.isEmpty ? "获取验证码" : "重新发送")) {
                        focus = nil
                        if platform == .sf { challenge = true } else { send() }
                    }
                    .font(.subheadline.bold())
                    .fixedSize()
                    .buttonStyle(.glass)
                    .disabled(store.ephemeral || cooldown > 0 || phone.count != 11 || !phone
                        .allSatisfy(\.isNumber)
                        || (platform == .ruyi && (random.isEmpty || captcha.isEmpty)))
                }
                if let error { Notice(text: error, symbol: "exclamationmark.triangle") }
                Button {
                    perform { try await login() }
                } label: {
                    HStack {
                        if busy {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                                .frame(width: 18, height: 18)
                        }
                        Text("登录并绑定").font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 28)
                    .foregroundStyle(.white)
                }
                .buttonStyle(.glassProminent)
                .tint(platform.color)
                .controlSize(.large)
                .disabled(store.ephemeral || sentTo.isEmpty || sentTo != phone || sms.isEmpty)
                Notice(text: "登录状态仅保存在本机钥匙串，可随时解除绑定。", symbol: "lock.fill")
                    .padding(.horizontal, 4)
            }
            .padding(20)
            .disabled(busy)
        }
        .scrollDismissesKeyboard(.immediately)
        .onScrollPhaseChange { _, phase in if phase == .interacting { focus = nil } }
    }

    private func field(@ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8, content: content)
            .padding(.leading, 20)
            .padding(.trailing, 12)
            .frame(minHeight: 58)
            .glassEffect(.regular, in: .capsule)
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        focus = nil
        error = nil
        Task {
            defer { busy = false }
            do { try await work() }
            catch CampusError.localStorage { self.error = "无法保存到钥匙串，请重新绑定。" }
            catch { self.error = ParcelFailure.message(error) }
        }
    }

    private func reloadCaptcha() async throws {
        captcha = ""
        random = ""
        picture = nil
        let result = try await api.ruyiCaptcha()
        guard let image = UIImage(data: result.image) else { throw ParcelFailure.invalid }
        picture = image
        random = result.random
    }

    private func send(validation: [String: String] = [:]) {
        perform {
            switch platform {
            case .sf: try await api.sfSend(phone: phone, validation: validation)
            case .ruyi:
                do { try await api.ruyiSend(phone: phone, random: random, captcha: captcha) }
                catch { try? await reloadCaptcha(); throw error }
            case .duoduo: _ = try await duoduo.login(phone: phone)
            case .cainiao: return
            }
            sentTo = phone
            cooldown = 60
            sms = ""
            focus = .sms
        }
    }

    private func login() async throws {
        let account: ParcelAccount
        switch platform {
        case .sf: account = try await api.sfLogin(phone: phone, sms: sms)
        case .ruyi: account = try await api.ruyiLogin(phone: phone, sms: sms)
        case .duoduo:
            guard let result = try await duoduo.login(phone: phone, sms: sms)
            else { throw ParcelFailure.invalid }
            account = result
        case .cainiao: return
        }
        try await save(account)
    }

    private func save(_ account: ParcelAccount) async throws {
        try await store.update(platform, account: account)
        dismiss()
    }
}

#if DEBUG
    #Preview("短信绑定") { NavigationStack { ParcelLogin(platform: .ruyi, store: .example()) } }
#endif
