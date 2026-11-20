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
    static let pink = Color(hex: 0xFF7A8A)
    static let text = Color(hex: 0xF6F0F2)
    static let dim = text.opacity(0.66)
    static let meta = text.opacity(0.62)
    static let stage = Color(hex: 0x0B0608)
    static let glassTint = Color(hex: 0x1C1418, 0.38)
    static let pillBG = Color(hex: 0x241E22, 0.82)
    static let hairline = Color.white.opacity(0.12)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// Crimson accent glow over the glass: two soft radial blobs, no opaque stage, so the Liquid Glass shows through.
struct AuroraBackground: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                blob(Color(red: 214 / 255, green: 38 / 255, blue: 66 / 255, opacity: 0.38), r: w * 0.55)
                    .position(x: w * 0.1, y: min(h * 0.05, 40))
                blob(Color(red: 150 / 255, green: 18 / 255, blue: 44 / 255, opacity: 0.32), r: w * 0.6)
                    .position(x: w * 0.85, y: h)
            }
        }
        .allowsHitTesting(false)
    }

    private func blob(_ c: Color, r: CGFloat) -> some View {
        Circle().fill(RadialGradient(colors: [c, c.opacity(0)], center: .center, startRadius: 0, endRadius: r))
            .frame(width: r * 2, height: r * 2)
    }
}

/// `.card` from the mockups.
struct CardBackground: ViewModifier {
    var radius: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .background(Color.white.opacity(0.055), in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Color.white.opacity(0.08)))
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

    /// `.glass`: translucent crimson tint over Liquid Glass, hairline border.
    func cosmoGlass(_ radius: CGFloat = 26) -> some View {
        self.background(Theme.glassTint, in: RoundedRectangle(cornerRadius: radius))
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.hairline))
    }
}
