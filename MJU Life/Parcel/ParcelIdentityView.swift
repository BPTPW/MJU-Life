import CoreImage.CIFilterBuiltins
import SwiftUI

@MainActor
extension ParcelIdentity {
    func render() throws -> UIImage {
        if format == .image {
            guard let data = ParcelClient.decodeImage(content), let image = UIImage(data: data)
            else { throw ParcelFailure.invalid }
            return image
        }
        let output: CIImage?
        if format == .qr {
            let generator = CIFilter.qrCodeGenerator()
            generator.message = Data(content.utf8)
            generator.correctionLevel = "M"
            output = generator.outputImage
        } else {
            let generator = CIFilter.code128BarcodeGenerator()
            generator.message = Data(content.utf8)
            generator.barcodeHeight = 88
            generator.quietSpace = 12
            output = generator.outputImage
        }
        guard let output, let image = CIContext().createCGImage(output, from: output.extent)
        else { throw ParcelFailure.invalid }
        return UIImage(cgImage: image)
    }
}

struct ParcelIdentityView: View {
    let store: ParcelStore
    let bind: () -> Void
    @Binding var selected: ParcelPlatform
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fullScreen = false
    @State private var code = IdentityDisplay()

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(ParcelPlatform.allCases) { platform in
                            let active = platform == selected
                            let lightTint = platform == .sf && colorScheme == .dark
                            let tint = lightTint ? Swatch.slate.ink : platform.color
                            let titleColor = lightTint ? Swatch.slate.fill : Color.white
                            Button {
                                withAnimation(.campus(reduceMotion)) { selected = platform }
                            } label: {
                                Text(platform.rawValue)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(active ? titleColor : Color.ink)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .glassEffect(.regular.tint(active ? tint : nil).interactive(),
                                                 in: .capsule)
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                            .accessibilityIdentifier("identity-" + platform.rawValue)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                if let account = store.accounts[selected] {
                    IdentityPanel(platform: selected, preview: account.preview, display: code,
                                  expanded: false, visible: !fullScreen) { fullScreen = true }
                        .padding(.horizontal, 18)
                    Notice(text: "请向驿站工作人员出示身份码，勿将截图发给他人。", symbol: "lock.fill")
                        .padding(.horizontal, 22)
                } else {
                    ContentUnavailableView {
                        Label(
                            "尚未绑定\(selected.accountName)账号",
                            systemImage: "person.crop.circle.badge.plus"
                        )
                    } description: {
                        Text("绑定后可查看\(selected.rawValue)身份码。")
                    } actions: {
                        Button("去绑定", action: bind).buttonStyle(.glassProminent)
                    }.padding(.top, 38)
                }
            }
        }
        .campusFeedback(.selection, trigger: selected)
        .fullScreenCover(isPresented: $fullScreen) {
            GeometryReader { proxy in
                let portrait = proxy.size.height > proxy.size.width
                IdentityPanel(platform: selected, preview: store.accounts[selected]?.preview ?? "",
                              display: code, expanded: true) { fullScreen = false }
                    .frame(width: portrait ? proxy.size.height : proxy.size.width,
                           height: portrait ? proxy.size.width : proxy.size.height)
                    .rotationEffect(.degrees(portrait ? 90 : 0))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .background(selected.color.ignoresSafeArea())
            .statusBarHidden()
            .persistentSystemOverlays(.hidden)
        }
        .environment(store)
    }
}

@Observable @MainActor
private final class IdentityDisplay {
    var platform: ParcelPlatform?
    var image: UIImage?
    var expires: Date?
    var error: String?
    var revision = 0

    func refresh() {
        image = nil
        error = nil
        revision += 1
    }

    func show(_ platform: ParcelPlatform, store: ParcelStore) async {
        while !Task.isCancelled {
            if self.platform != platform || image == nil || (expires ?? .distantFuture) <= Date() {
                self.platform = platform
                image = nil
                error = nil
                do {
                    let identity = try await store.identity(platform)
                    try Task.checkCancellation()
                    guard (identity.expires ?? .distantFuture) > Date()
                    else { throw ParcelFailure.invalid }
                    image = try identity.render()
                    expires = identity.expires
                } catch {
                    if !Task.isCancelled { self.error = ParcelFailure.message(error) }
                    return
                }
            }
            guard let expires else { return }
            do { try await Task.sleep(for: .seconds(max(1, expires.timeIntervalSinceNow))) }
            catch { return }
        }
    }
}

private struct IdentityPanel: View {
    let platform: ParcelPlatform
    let preview: String
    let display: IdentityDisplay
    let expanded: Bool
    var visible = true
    let toggle: () -> Void
    @Environment(ParcelStore.self) private var store
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if expanded {
                HStack(spacing: 12) {
                    Color.clear.frame(width: 44)
                    content.frame(maxWidth: .infinity, maxHeight: .infinity)
                    VStack {
                        refreshButton
                        Spacer()
                        expandButton
                    }
                }
            } else {
                VStack(spacing: 18) {
                    HStack {
                        Text(platform.rawValue).font(.title3.bold())
                        Text(preview).font(.subheadline).opacity(0.9)
                        Spacer()
                        refreshButton
                    }
                    content.frame(maxWidth: .infinity, minHeight: 236, maxHeight: 356)
                    HStack {
                        countdown
                        Spacer()
                        expandButton
                    }.font(.subheadline)
                }
            }
        }
        .padding(expanded ? 8 : 18)
        .foregroundStyle(.white)
        .background(platform.color, in: .rect(cornerRadius: expanded ? 0 : 26))
        .task(id: "\(platform.id)-\(display.revision)-\(phase)-\(visible)") {
            if visible && phase == .active { await display.show(platform, store: store) }
        }
        .campusFeedback(.selection, trigger: display.revision)
    }

    @ViewBuilder private var content: some View {
        if phase != .active {
            Image(systemName: "lock.fill").font(.largeTitle)
        } else if display.platform == platform, let image = display.image {
            Image(uiImage: image)
                .interpolation(.none)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .padding(platform == .cainiao ? 30 : 10)
                .background(.white, in: .rect(cornerRadius: 18))
                .accessibilityLabel("\(platform.rawValue)身份码")
                .accessibilityIdentifier("identityImage")
                .privacySensitive()
        } else if display.platform == platform, let error = display.error {
            Text(error).multilineTextAlignment(.center)
        } else {
            ProgressView("正在获取身份码…").tint(.white)
        }
    }

    @ViewBuilder private var countdown: some View {
        if display.platform == platform && display.image != nil {
            if let expires = display.expires {
                TimelineView(.periodic(from: .now, by: 1)) { tick in
                    let seconds = max(0, Int(ceil(expires.timeIntervalSince(tick.date))))
                    Text("\(seconds) 秒后自动刷新")
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(.campus(reduceMotion), value: seconds)
                }
            } else { Text("长期有效") }
        }
    }

    private var refreshButton: some View {
        control("刷新身份码", symbol: "arrow.clockwise", id: "refreshIdentity") { display.refresh() }
    }

    private var expandButton: some View {
        control(expanded ? "退出全屏" : "全屏显示",
                symbol: expanded ? "xmark" : "arrow.up.left.and.arrow.down.right",
                id: expanded ? "closeIdentity" : "expandIdentity", action: toggle)
    }

    private func control(_ title: String, symbol: String, id: String,
                         action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 44, height: 44)
                .glassEffect(.clear.interactive(), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

#if DEBUG
    #Preview("身份码") {
        @Previewable @State var selected = ParcelPlatform.cainiao
        ParcelIdentityView(store: .example(), bind: {}, selected: $selected)
    }

    #Preview("驿收发 · 深色") {
        @Previewable @State var selected = ParcelPlatform.sf
        ParcelIdentityView(store: .example(), bind: {}, selected: $selected)
            .background(Color.canvas)
            .preferredColorScheme(.dark)
    }

    #Preview("身份码面板") {
        IdentityPanel(
            platform: .sf,
            preview: "•••• 3022",
            display: IdentityDisplay(),
            expanded: false
        ) {}
            .environment(ParcelStore.example())
            .padding()
    }
#endif
