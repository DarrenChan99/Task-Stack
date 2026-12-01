import SwiftUI

extension Color {
    init(hex: UInt32, _ alpha: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }
}

/// Tokens from docs/V1-PLAN.md Decisions and docs/design/Today.html.
enum Theme {
    static let red = Color(hex: 0xFF5C6C)
    static let redSoft = Color(hex: 0xFF8A96)
    static let amber = Color(hex: 0xFFB86B)
    static let green = Color(hex: 0x7EE2A8)
    /// Runway lane colors (coral, amber, violet, cyan), kept apart from the weight colors.
    static let runway = [Color(hex: 0xFF7A8A), Color(hex: 0xFFB86B), Color(hex: 0xB794FF), Color(hex: 0x6CD4FF)]
    /// One handcrafted palette per theme: accent, the top wash, the Month load ramp (quiet → full), text.
    struct Palette {
        var accent: Color, wash: Color, rampLow: Color, rampHigh: Color, text: Color
    }
    static let palettes: [String: Palette] = [
        "crimson": Palette(accent: Color(hex: 0xFF7A8A), wash: Color(hex: 0xFF7A8A), rampLow: Color(hex: 0x5A2430),
                           rampHigh: Color(hex: 0xFF7A8A), text: Color(hex: 0xF6F0F2)),
        "graphite": Palette(accent: Color(hex: 0xB9BDC7), wash: Color(hex: 0xB9BDC7), rampLow: Color(hex: 0x3A3D44),
                            rampHigh: Color(hex: 0xB9BDC7), text: Color(hex: 0xF6F0F2)),
        "midnight": Palette(accent: Color(hex: 0x6CA8FF), wash: Color(hex: 0x6CA8FF), rampLow: Color(hex: 0x24365A),
                            rampHigh: Color(hex: 0x6CA8FF), text: Color(hex: 0xF6F0F2)),
        "glacier": Palette(accent: Color(hex: 0x5EA8FF), wash: Color(hex: 0x8CC4FF), rampLow: Color(hex: 0x2A4E7A),
                           rampHigh: Color(hex: 0x7DB9FF), text: Color(hex: 0xEEF3FA)),
    ]
    /// User-picked theme, UserDefaults "accent" (legacy "blue" = midnight). `red` stays for attention states only.
    static func palette(_ name: String?) -> Palette { palettes[name == "blue" ? "midnight" : name ?? ""] ?? palettes["crimson"]! }
    static var palette: Palette { palette(UserDefaults.standard.string(forKey: "accent")) }
    static var accent: Color { palette.accent }
    static let themes = [("Crimson", "crimson"), ("Graphite", "graphite"), ("Midnight", "midnight"), ("Glacier", "glacier")]
    static var text: Color { palette.text }
    static var dim: Color { text.opacity(0.66) }
    static var meta: Color { text.opacity(0.62) }
    static let stage = Color(hex: 0x0B0608)
    static let glassTint = Color(hex: 0x16161A, 0.22)
    static let pillBG = Color(hex: 0x241E22, 0.82)
    static let hairline = Color.white.opacity(0.12)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// One faint accent wash at the top of the glass, gone by 35% height. No radial hot spots: the glass does the work.
struct AuroraBackground: View {
    @AppStorage("accent") private var accent = "crimson"

    var body: some View {
        LinearGradient(stops: [.init(color: Theme.palette(accent).wash.opacity(0.06), location: 0),
                               .init(color: .clear, location: 0.35)],
                       startPoint: .top, endPoint: .bottom)
            .allowsHitTesting(false)
    }
}

/// `.card` from the mockups.
struct CardBackground: ViewModifier {
    var radius: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.07)))
    }
}

/// `.btn`, `.btn.p` (primary), `.btn.r` (red), plain = transparent background.
struct CosmoButtonStyle: ButtonStyle {
    enum Kind { case normal, primary, red, plain }
    var kind: Kind = .normal
    var height: CGFloat = 36
    var fontSize: CGFloat = 13
    var fill = false
    var radius: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        let (bg, fg, border): (Color, Color, Color) = switch kind {
        case .normal: (Color.white.opacity(configuration.isPressed ? 0.14 : 0.08), Theme.text, Theme.hairline)
        case .primary: (Theme.text.opacity(configuration.isPressed ? 0.85 : 1), Color(hex: 0x1A0E12), Theme.text)
        case .red: (Theme.red.opacity(0.18), Color(hex: 0xFFD6DA), Theme.red.opacity(0.5))
        case .plain: (Color.white.opacity(configuration.isPressed ? 0.08 : 0), Theme.text, Theme.hairline)
        }
        let r = radius ?? (height >= 36 ? 11 : 9)
        return configuration.label
            .font(.system(size: fontSize, weight: .semibold))
            .padding(.horizontal, 14)
            .frame(maxWidth: fill ? .infinity : nil)
            .frame(height: height)
            .foregroundStyle(fg)
            .background(bg, in: RoundedRectangle(cornerRadius: r))
            .overlay(RoundedRectangle(cornerRadius: r).strokeBorder(border))
            .contentShape(Rectangle())
    }
}

extension View {
    func card(_ radius: CGFloat = 16) -> some View { modifier(CardBackground(radius: radius)) }

    /// Reminder cards float over any app, often a white page: an opaque dark base keeps the light text legible
    /// (glass let it wash out). Its small shadow fits inside the clear margin the panels leave, so it never clips into a hard edge.
    func reminderCard(_ radius: CGFloat, tint: Color) -> some View {
        self.background { AuroraBackground() }
            .background(Theme.stage.opacity(0.94), in: RoundedRectangle(cornerRadius: radius))
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(tint.opacity(0.7), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.3), radius: 12, y: 6)
            .foregroundStyle(Theme.text)
    }

    /// `.glass`: light neutral tint over Liquid Glass, hairline border, 1px inner top highlight.
    func cosmoGlass(_ radius: CGFloat = 26) -> some View {
        self.background(Theme.glassTint, in: RoundedRectangle(cornerRadius: radius))
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.hairline))
            .overlay(RoundedRectangle(cornerRadius: radius).inset(by: 1)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                .allowsHitTesting(false))
    }
}
