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
    static let glassTint = Color(hex: 0x1C1418, 0.56)
    static let pillBG = Color(hex: 0x241E22, 0.82)
    static let hairline = Color.white.opacity(0.12)

    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

/// `.aur` from Today.html: four blurred radial blobs on near-black.
struct AuroraBackground: View {
    private let blobs: [(x: CGFloat, y: CGFloat, rx: CGFloat, ry: CGFloat, color: Color)] = [
        (0.18, 0.12, 0.45, 0.35, Color(red: 214 / 255, green: 38 / 255, blue: 66 / 255, opacity: 0.55)),
        (0.88, 0.28, 0.40, 0.40, Color(red: 140 / 255, green: 22 / 255, blue: 70 / 255, opacity: 0.50)),
        (0.40, 0.95, 0.60, 0.40, Color(red: 120 / 255, green: 14 / 255, blue: 38 / 255, opacity: 0.60)),
        (0.70, 0.70, 0.30, 0.25, Color(red: 1, green: 90 / 255, blue: 80 / 255, opacity: 0.18)),
    ]

    var body: some View {
        GeometryReader { g in
            // CSS box is inset:-10%, so the gradient box is 120% of the view.
            let w = g.size.width * 1.2, h = g.size.height * 1.2
            ZStack {
                Theme.stage
                ForEach(blobs.indices, id: \.self) { i in
                    let b = blobs[i]
                    Circle()
                        .fill(RadialGradient(colors: [b.color, b.color.opacity(0)], center: .center,
                                             startRadius: 0, endRadius: w * b.rx * 0.7))
                        .frame(width: w * b.rx * 2, height: w * b.rx * 2)
                        .scaleEffect(x: 1, y: (h * b.ry) / (w * b.rx))
                        .position(x: w * b.x - g.size.width * 0.1, y: h * b.y - g.size.height * 0.1)
                }
            }
            .blur(radius: 10)
        }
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
