import SwiftUI

extension Color {
    init(day: UInt32, night: UInt32) {
        self.init(uiColor: UIColor { traits in
            let value = traits.userInterfaceStyle == .dark ? night : day
            return UIColor(red: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        })
    }

    static let canvas = Color(day: 0xF7F7F2, night: 0x10131D)
    static let paper = Color(day: 0xFFFFFF, night: 0x1D2230)
    static let ink = Color(day: 0x182443, night: 0xF2F5FF)
    static let muted = Color(day: 0x626C82, night: 0xABB6CF)
    static let hairline = Color(day: 0xE5E8EF, night: 0x303747)
    static let cobalt = Color(day: 0x2751DB, night: 0x8AACFF)
    static let brand = Color(red: 0.15, green: 0.31, blue: 0.87)
    static let sun = Color(red: 1, green: 0.83, blue: 0.34)
}

struct Swatch {
    let fill: Color
    let ink: Color

    init(_ light: UInt32, _ text: UInt32, _ dark: UInt32, _ bright: UInt32) {
        fill = Color(day: light, night: dark)
        ink = Color(day: text, night: bright)
    }

    static let blue = Swatch(0xE0EBFF, 0x204CB2, 0x26395F, 0xB4CEFF)
    static let mint = Swatch(0xD7F3E9, 0x10634E, 0x163F37, 0xA2F0D5)
    static let amber = Swatch(0xFFEACB, 0x904311, 0x513522, 0xFFC798)
    static let purple = Swatch(0xEAE3FF, 0x5D38A7, 0x3B3059, 0xD8C4FF)
    static let pink = Swatch(0xFFDFE3, 0x9B324D, 0x522B38, 0xFFBECB)
    static let sky = Swatch(0xD9F2FC, 0x0D5776, 0x1D3B4C, 0xA8E6FF)
    static let lemon = Swatch(0xFFF0B5, 0x775309, 0x453C1E, 0xFFF1AB)
    static let slate = Swatch(0xECEFF5, 0x4D5B74, 0x303747, 0xCBD6EF)
    static let palette: [Self] = [.blue, .mint, .amber, .purple, .pink, .sky, .lemon, .slate]
}

extension AcademicSchedule {
    func color(for course: Course) -> Swatch {
        let keys = Set((courses + extras).map(\.colorKey)).sorted()
        let index = keys.firstIndex(of: course.colorKey) ?? 0
        return Swatch.palette[index % Swatch.palette.count]
    }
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
