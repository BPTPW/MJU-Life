import SwiftUI

struct LoginView: View {
    @Environment(AcademicStore.self) private var academic
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var username = ""
    @State private var password = ""
    @State private var code = ""
    @State private var errorCount = 0
    @FocusState private var focus: Field?
    private enum Field { case name, password, code }

    private var canSubmit: Bool {
        !academic.busy && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            !password.isEmpty && (academic.captcha == nil || !code.isEmpty)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("统一身份认证").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text("登录闽江大学账号，同步课表与考试。")
                        .font(.subheadline)
                        .foregroundStyle(Color.muted)
                }
                VStack(spacing: 0) {
                    HStack {
                        Image(systemName: "person").frame(width: 25).foregroundStyle(Color.muted)
                        TextField("学号", text: $username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .focused($focus, equals: .name)
                            .submitLabel(.next)
                            .onSubmit { focus = .password }
                            .accessibilityIdentifier("studentID")
                    }.frame(minHeight: 58)
                    Divider()
                    HStack {
                        Image(systemName: "lock").frame(width: 25).foregroundStyle(Color.muted)
                        SecureField("统一身份认证密码", text: $password)
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                            .submitLabel(academic.captcha == nil ? .go : .next)
                            .onSubmit {
                                if academic.captcha == nil { submit() } else { focus = .code }
                            }
                            .accessibilityIdentifier("studentPassword")
                    }.frame(minHeight: 58)
                    if let data = academic.captcha {
                        Divider()
                        HStack {
                            TextField("图形验证码", text: $code)
                                .focused($focus, equals: .code)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .submitLabel(.go)
                                .onSubmit(submit)
                            Button { Task { await academic.reloadCaptcha() } } label: {
                                if let picture = UIImage(data: data) {
                                    Image(uiImage: picture).resizable().scaledToFit().frame(
                                        width: 96,
                                        height: 40
                                    )
                                } else { Label("换一张", systemImage: "arrow.clockwise") }
                            }.accessibilityLabel("刷新验证码")
                        }.frame(minHeight: 60)
                    }
                }
                .padding(.horizontal, 18)
                .campusCard()
                .disabled(academic.busy)
                .animation(.campus(reduceMotion), value: academic.captcha != nil)
                if let message = academic.message {
                    Notice(text: message, symbol: "exclamationmark.circle.fill")
                    if academic.needsLogin {
                        Link("打开学校统一身份认证", destination: CampusHTTP.login).font(.subheadline)
                    }
                }
                Button(action: submit) {
                    HStack {
                        if academic.busy { ProgressView().tint(.white) }
                        Text(academic.busy ? "正在同步…" : "登录并同步").font(.headline)
                    }.frame(maxWidth: .infinity, minHeight: 42)
                }
                .buttonStyle(.glassProminent)
                .tint(.brand)
                .disabled(!canSubmit)
                .accessibilityIdentifier("submitLogin")
                Notice(text: "账号和密码保存在本机钥匙串，登录失效时用于自动重登。退出登录会清除它们和教务缓存。", symbol: "lock.shield")
                Notice(
                    text: "密码仅通过 HTTPS 提交给学校认证服务。教务系统使用 HTTP，票据及课表可能明文传输，请在可信网络中使用。",
                    symbol: "network"
                )
            }
            .padding(22)
            .foregroundStyle(Color.ink)
        }
        .background(Color.canvas)
        .scrollDismissesKeyboard(.immediately)
        .interactiveDismissDisabled(academic.busy)
        .onAppear { username = academic.username ?? "" }
        .onDisappear { academic.resetLogin() }
        .campusFeedback(.error, trigger: errorCount)
    }

    private func submit() {
        guard canSubmit else { return }
        focus = nil
        Task {
            if await academic.login(username: username, password: password, code: code) {
                password = ""
                dismiss()
            } else {
                errorCount += 1
                code = ""
                if academic.captcha != nil { focus = .code }
            }
        }
    }
}

#if DEBUG
    #Preview { NavigationStack { LoginView() }.exampleEnvironment(signedIn: false) }
#endif
