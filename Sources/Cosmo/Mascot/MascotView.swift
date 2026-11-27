import SwiftUI

/// Pixel-perfect sprite: whole-number scale only (×3 header/banners, ×6 takeover), no smoothing.
struct MascotView: View {
    let state: MascotState
    let scale: Int
    @AppStorage("mascot") private var animal = "tiger"   // re-render on a Settings pick

    var body: some View {
        let size = CGSize(width: MascotState.spriteSize.width * CGFloat(scale), height: MascotState.spriteSize.height * CGFloat(scale))
        ZStack(alignment: .topTrailing) {
            if let img = state.image {
                Image(nsImage: img).interpolation(.none).resizable().frame(width: size.width, height: size.height)
            } else {
                Color.clear.frame(width: size.width, height: size.height)
            }
            if let mark = state.mark {
                Text(mark)
                    .font(.system(size: CGFloat(scale) * 3.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(state == .alert ? Theme.red : Theme.dim)
                    .offset(x: CGFloat(scale) * 3, y: -CGFloat(scale) * 2)
                    .phaseAnimator([0.0, 1.0]) { v, p in v.opacity(0.55 + 0.45 * p) } animation: { _ in .easeInOut(duration: 0.9) }
            }
        }
        .accessibilityLabel("\(animal.capitalized), \(state.rawValue)")
    }
}
