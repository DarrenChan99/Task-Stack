import SwiftUI
import CosmoCore

/// Focus-streak flame, drawn per tier (see docs/design/ideas/Streak.png).
/// `progress` is today's goal fraction: below 1 it's an outline filling bottom-up in the tier colour.
/// 0 days with no progress, or a missed day, is the plain grey outline.
struct FlameView: View {
    var days: Int
    var progress: Double = 1
    var size: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tier: FlameTier.Tier { FlameTier.tier(days: days) }

    var body: some View {
        let lit = progress >= 1
        let style = Style.of(days == 0 && progress > 0 ? .spark : tier)
        ZStack {
            if tier == .outline && progress <= 0 {
                FlameShape().stroke(Color.gray.opacity(0.7), style: StrokeStyle(lineWidth: max(1, size / 12), lineJoin: .round))
                    .frame(width: size * 0.8, height: size * 0.8)
            } else if !lit {
                let f = size * 0.8
                FlameShape().stroke(style.top, style: StrokeStyle(lineWidth: max(1, size / 12), lineJoin: .round))
                    .frame(width: f, height: f)
                FlameShape().fill(LinearGradient(colors: [style.top, style.bottom], startPoint: .top, endPoint: .bottom))
                    .frame(width: f, height: f)
                    .mask(alignment: .bottom) { Rectangle().frame(height: f * min(max(progress, 0), 1)) .frame(height: f, alignment: .bottom) }
            } else {
                litFlame(style)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func litFlame(_ s: Style) -> some View {
        let f = size * (s.sparks > 0 || s.halo ? 0.74 : 0.9)
        if s.halo {
            Circle().strokeBorder(.white.opacity(0.55), lineWidth: max(1, size / 14)).frame(width: size * 0.98, height: size * 0.98)
        }
        if s.rays {
            ForEach(0..<8, id: \.self) { i in
                Capsule().fill(s.top.opacity(0.7)).frame(width: max(1, size / 18), height: size * 0.09)
                    .offset(y: -size * 0.46).rotationEffect(.degrees(Double(i) * 45 + 22))
            }
        }
        if s.sparks > 0 {
            Ellipse().stroke(s.top.opacity(0.55), lineWidth: max(0.6, size / 28)).frame(width: size, height: size * 0.3).offset(y: size * 0.06)
        }
        if let back = s.back {
            FlameShape().fill(back.opacity(0.7)).frame(width: f * 0.8, height: f * 0.8).offset(x: f * 0.12, y: -f * 0.1)
        }
        FlameShape().fill(LinearGradient(colors: [s.top, s.bottom], startPoint: .top, endPoint: .bottom))
            .frame(width: f, height: f).shadow(color: s.glow.opacity(0.7), radius: size * 0.15)
        if let core = s.core {
            FlameShape().fill(LinearGradient(colors: [core, core.opacity(0.5)], startPoint: .top, endPoint: .bottom))
                .frame(width: f * 0.34, height: f * 0.46).offset(y: f * 0.26)
        }
        ForEach(0..<s.embers, id: \.self) { i in
            Circle().fill(s.top).frame(width: size * 0.07, height: size * 0.07)
                .offset(x: size * (i == 0 ? -0.2 : 0.2), y: -size * (i == 0 ? 0.32 : 0.4))
        }
        if s.sparks > 0 { orbit(s) }
    }

    /// Sparks circle the ellipse; frozen at even spacing when Reduce Motion is on.
    @ViewBuilder private func orbit(_ s: Style) -> some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { ctx in
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate / 3
            ForEach(0..<s.sparks, id: \.self) { i in
                let a = (t + Double(i) / Double(s.sparks)) * 2 * .pi
                Circle().fill(.white).frame(width: size * 0.08, height: size * 0.08)
                    .offset(x: cos(a) * size * 0.5, y: size * 0.06 + sin(a) * size * 0.15)
            }
        }
    }

    private struct Style {
        var top: Color, bottom: Color, glow: Color
        var core: Color? = nil
        var back: Color? = nil
        var embers = 0, sparks = 0
        var rays = false, halo = false

        static func of(_ t: FlameTier.Tier) -> Style {
            func c(_ h: UInt32) -> Color { Color(hex: h) }
            switch t {
            case .outline, .spark: return Style(top: c(0xE8A06A), bottom: c(0xC4663A), glow: c(0xC4663A).opacity(0.4))
            case .flame: return Style(top: c(0xFFA94D), bottom: c(0xF2692B), glow: c(0xFF8A3D), core: c(0xFFD9A0))
            case .blaze: return Style(top: c(0xFFC24D), bottom: c(0xE8381F), glow: c(0xFF6A2B), core: c(0xFFF3C4), embers: 1)
            case .blueFlame: return Style(top: c(0x5AB4FF), bottom: c(0x2F7DE8), glow: c(0x3C8CFF), core: c(0xBFE6FF))
            case .blueBlaze: return Style(top: c(0x4F7BFF), bottom: c(0x2748D8), glow: c(0x3A5CFF), core: c(0xFFFFFF), embers: 1)
            case .blueInferno: return Style(top: c(0x4F8CFF), bottom: c(0x1F3FC8), glow: c(0x3A6CFF), core: c(0xFFFFFF), back: c(0x4FD0F0), embers: 2)
            case .violetFlame: return Style(top: c(0xB38CFF), bottom: c(0x8A4FE8), glow: c(0x9B6CFF))
            case .violetBlaze: return Style(top: c(0xA070FF), bottom: c(0x6A34D8), glow: c(0x8A5CFF), core: c(0xFFFFFF), embers: 1)
            case .violetOrbit: return Style(top: c(0xA070FF), bottom: c(0x6A34D8), glow: c(0x8A5CFF), core: c(0xFFFFFF), sparks: 1)
            case .magentaCosmic: return Style(top: c(0xFF7AF0), bottom: c(0xA83CE8), glow: c(0xE05CFF), core: c(0xFFFFFF), back: c(0x8A4FE8), embers: 1, sparks: 2)
            case .supernova: return Style(top: c(0xFFFFFF), bottom: c(0x6FD3F5), glow: c(0x7FDCFF), core: c(0xE6F8FF), sparks: 2, rays: true)
            case .supernovaHalo: return Style(top: c(0xFFFFFF), bottom: c(0x6FD3F5), glow: c(0x7FDCFF), core: c(0xE6F8FF), sparks: 3, rays: true, halo: true)
            }
        }
    }
}

/// Flame with a leaning tip and a side tongue (the notch on the left is what keeps it from reading as a drop), unit square.
struct FlameShape: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var path = Path()
        path.move(to: p(0.54, 0))
        path.addCurve(to: p(0.87, 0.6), control1: p(0.62, 0.22), control2: p(0.9, 0.36))
        path.addCurve(to: p(0.5, 1), control1: p(0.87, 0.84), control2: p(0.71, 1))
        path.addCurve(to: p(0.13, 0.62), control1: p(0.29, 1), control2: p(0.13, 0.84))
        path.addCurve(to: p(0.25, 0.27), control1: p(0.13, 0.46), control2: p(0.19, 0.35))   // side tongue tip
        path.addCurve(to: p(0.38, 0.45), control1: p(0.29, 0.36), control2: p(0.33, 0.43))   // notch
        path.addCurve(to: p(0.54, 0), control1: p(0.41, 0.27), control2: p(0.47, 0.12))
        path.closeSubpath()
        return path
    }
}
