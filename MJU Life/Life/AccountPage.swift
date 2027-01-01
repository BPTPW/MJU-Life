import SwiftUI

struct AccountPage: View {
    let water: Bool
    @Environment(LifeStore.self) private var life
    @State private var phone = ""
    @State private var secret = ""
    @State private var captcha = ""
    @State private var uuid = ""
    @State private var image: UIImage?
    @State private var sms = false
    @State private var sent = false
    @State private var busy = false
    @State private var bound = false
    @State private var errorText: String?
    @State private var summary: AccountSummary?
    private let api = CampusServices()

    var body: some View {
        Form {
            if bound {
                Section("已绑定") {
                    Text(phone)
                    if let summary {
                        ForEach(summary.fields.filter { !$0.isEmpty }.enumerated(),
                                id: \.offset)
                        { _, text in
                            Text(text)
                        }
                    }
                    Button("刷新") { Task { await reload() } }
                    Button("解除绑定", role: .destructive) {
                        Task {
                            await perform {
                                try await life.unbind(water: water)
                                bound = false
                                summary = nil
                                phone = ""
                                if !water { try await challenge() }
                            }
                        }
                    }
                }
            } else {
                Section("绑定本人账户") {
                    TextField("手机号", text: $phone)
                        .keyboardType(.numberPad)
                        .onChange(of: phone) { sent = false }
                    if water {
                        TextField("直饮水会员 UID", text: $secret).keyboardType(.numberPad)
                        Text("亚都使用明文 HTTP 查询，请在可信网络下操作。UID 与水卡档案编号不同。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("登录方式", selection: $sms) {
                            Text("密码").tag(false)
                            Text("短信").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .onChange(of: sms) { secret = "" }
                        HStack {
                            TextField("图形验证码", text: $captcha).textInputAutocapitalization(.never)
                            Button {
                                Task { await perform { try await challenge() } }
                            } label: {
                                if let image {
                                    Image(uiImage: image).resizable().scaledToFit().frame(
                                        width: 110, height: 44
                                    )
                                } else {
                                    Text("获取图片")
                                }
                            }
                        }
                        if sms {
                            Button(sent ? "重新发送" : "发送短信验证码") {
                                Task {
                                    await perform {
                                        try await api.sendCode(
                                            phone: phone,
                                            uuid: uuid,
                                            captcha: captcha
                                        )
                                        sent = true
                                    }
                                }
                            }
                            .disabled(life.ephemeral || phone.count != 11 || captcha
                                .isEmpty || image == nil)
                            TextField("短信验证码", text: $secret)
                                .textContentType(.oneTimeCode)
                                .keyboardType(
                                    .numberPad
                                )
                        } else {
                            SecureField("小依密码", text: $secret)
                        }
                    }
                    Button("登录并绑定") { Task { await bind() } }
                        .disabled(
                            life.ephemeral || phone.count != 11 || !phone.allSatisfy(\.isNumber)
                                || secret.isEmpty
                                || (water
                                    ? (Int(secret) ?? 0) <= 0
                                    : (sms ? !sent : image == nil || captcha.isEmpty))
                        )
                }
            }
            if busy { ProgressView() }
            if let errorText { Text(errorText).foregroundStyle(.red) }
            if let summary {
                Section(water ? "最近流水" : "洗衣记录") {
                    if summary.history.isEmpty { Text("暂无记录") }
                    ForEach(summary.history.enumerated(), id: \.offset) { _, text in
                        Text(text).font(.subheadline)
                    }
                }
            }
        }
        .disabled(busy)
        .navigationTitle(water ? "亚都直饮水" : "小依洗衣机")
        .navigationBarTitleDisplayMode(.inline)
        .task { await reload() }
    }

    private func perform(_ work: () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        errorText = nil
        do { try await work() } catch { errorText = AcademicStore.explain(error) }
    }

    private func challenge() async throws {
        uuid = UUID().uuidString.lowercased()
        captcha = ""
        sent = false
        image = nil
        image = try UIImage(data: await api.challenge(uuid))
        if image == nil { throw CampusError.malformed("请重新获取图形验证码。") }
    }

    private func reload() async {
        await perform {
            if let binding = try await life.binding(water: water) {
                phone = binding.phone
                bound = true
                summary = try await life.account(binding, water: water)
            } else if !water && !life.ephemeral {
                try await challenge()
            }
        }
    }

    private func bind() async {
        await perform {
            var binding = AccountBinding(phone: phone, secret: water ? secret : "")
            if !water {
                binding = try await api.signIn(
                    binding, uuid: uuid, captcha: captcha,
                    password: sms ? "" : secret, sms: sms ? secret : ""
                )
            }
            defer { secret = "" }
            summary = try await life.account(binding, water: water, new: true)
            bound = true
        }
    }
}

#if DEBUG
    #Preview { NavigationStack { AccountPage(water: false) }.exampleEnvironment() }
#endif
