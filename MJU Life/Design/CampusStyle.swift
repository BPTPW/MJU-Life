import SwiftUI

struct Swatch {
    let fill: Color
    let ink: Color

    static let blue = Swatch(fill: .blueFill, ink: .blueInk)
    static let mint = Swatch(fill: .mintFill, ink: .mintInk)
    static let amber = Swatch(fill: .amberFill, ink: .amberInk)
    static let purple = Swatch(fill: .purpleFill, ink: .purpleInk)
    static let pink = Swatch(fill: .pinkFill, ink: .pinkInk)
    static let sky = Swatch(fill: .skyFill, ink: .skyInk)
    static let lemon = Swatch(fill: .lemonFill, ink: .lemonInk)
    static let slate = Swatch(fill: .slateFill, ink: .slateInk)
    static let palette: [Self] = [.blue, .mint, .amber, .purple, .pink, .sky, .lemon, .slate]
}

extension View {
    func campusCard(_ color: Color = .paper, radius: CGFloat = 22) -> some View {
        background(color, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .strokeBorder(Color.ink.opacity(0.055))
            }
            .shadow(color: .black.opacity(0.035), radius: 7, y: 3)
    }

    func campusFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T) -> some View {
        modifier(CampusFeedback(feedback: feedback, trigger: trigger))
    }
}

private struct CampusFeedback<T: Equatable>: ViewModifier {
    @AppStorage("haptics") private var enabled = true
    let feedback: SensoryFeedback
    let trigger: T

    func body(content: Content) -> some View {
        content.sensoryFeedback(feedback, trigger: trigger) { _, _ in enabled }
    }
}

extension Animation {
    static func campus(_ reduce: Bool) -> Self? {
        reduce ? nil : .snappy(duration: 0.32, extraBounce: 0.05)
    }
}

struct PageTitle: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(Color.ink)
                .accessibilityAddTraits(.isHeader)
            if let subtitle { Text(subtitle).foregroundStyle(Color.muted).font(.subheadline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct IconTile: View {
    let name: String
    var swatch: Swatch = .blue
    var size: CGFloat = 44

    var body: some View {
        Image(systemName: name)
            .font(.system(size: size * 0.46, weight: .medium))
            .foregroundStyle(swatch.ink)
            .frame(width: size, height: size)
            .background(swatch.fill, in: RoundedRectangle(cornerRadius: size * 0.33))
            .accessibilityHidden(true)
    }
}

struct Notice: View {
    let text: String
    var symbol = "info.circle.fill"

    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) }
            icon: { Image(systemName: symbol) }
            .font(.footnote)
            .foregroundStyle(Color.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("标题") { PageTitle(title: "活动", subtitle: "12月29日 · 周二").padding() }
#Preview("功能图标") { IconTile(name: "bolt.fill", swatch: .amber) }
#Preview("提示") { Notice(text: "当前显示的是上次同步的数据。").padding() }
