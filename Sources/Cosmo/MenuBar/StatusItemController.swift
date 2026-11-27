import AppKit

/// Menu bar icon: three stripes. States follow the nag ladder: all dim (L0), one lit (L1), two lit (L2),
/// three red + pulse (L3), red pill with stripes and live minute counter (L4).
nonisolated enum IconState: Equatable, Sendable {
    case outline, dot, solid, alert
    case counter(minutes: Int)
}

final class StatusItemController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var pulse: Timer?
    private var pulseOn = true
    private(set) var state: IconState = .solid
    /// Lock in shows a small lock beside the stripes.
    var locked = false { didSet { if locked != oldValue { render() } } }

    init(onClick: @escaping () -> Void) {
        let target = ClickTarget(onClick)
        self.clickTarget = target
        item.button?.target = target
        item.button?.action = #selector(ClickTarget.fire)
        set(.outline)
    }

    private let clickTarget: ClickTarget

    /// Screen rect of the button, for anchoring the panel.
    var buttonFrame: NSRect? {
        guard let b = item.button, let w = b.window else { return nil }
        return w.convertToScreen(b.convert(b.bounds, to: nil))
    }

    func set(_ new: IconState) {
        guard new != state else { return }
        state = new
        pulse?.invalidate()
        pulse = nil
        render()
        if new == .alert {
            pulse = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.pulseOn.toggle()
                    self.item.button?.alphaValue = self.pulseOn ? 1 : 0.45
                }
            }
        }
    }

    private func render() {
        item.button?.alphaValue = 1
        item.button?.image = Self.image(for: state, locked: locked)
        item.button?.setAccessibilityLabel(locked ? "Cosmo, locked in" : "Cosmo")
    }

    // MARK: drawing

    /// Three vertical rounded stripes in a 16×14 box, x offset by `x`.
    nonisolated static func stripes(x: CGFloat = 0, y: CGFloat = 0) -> [NSBezierPath] {
        (0..<3).map { i in
            NSBezierPath(roundedRect: NSRect(x: x + CGFloat(i) * 6.5, y: y, width: 3, height: 14), xRadius: 1.5, yRadius: 1.5)
        }
    }

    /// nonisolated: NSImage may run the drawing handlers on any thread.
    nonisolated static func image(for state: IconState, locked: Bool = false) -> NSImage {
        let red = NSColor(red: 1, green: 0x5C / 255, blue: 0x6C / 255, alpha: 1)
        if case .counter(let m) = state {
            let text = NSAttributedString(string: "\(m)m", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white,
            ])
            let size = NSSize(width: 7 + 16 + 5 + ceil(text.size().width) + 7, height: 18)
            return NSImage(size: size, flipped: false) { r in
                red.setFill()
                NSBezierPath(roundedRect: r, xRadius: 9, yRadius: 9).fill()
                NSColor.white.setFill()
                stripes(x: 7, y: 2).forEach { $0.fill() }
                text.draw(at: NSPoint(x: 7 + 16 + 5, y: (r.height - text.size().height) / 2))
                return true
            }
        }
        let lit = switch state { case .outline: 0; case .dot: 1; case .solid: 2; default: 3 }
        let lock = locked ? NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold)) : nil
        let img = NSImage(size: NSSize(width: lock == nil ? 16 : 26, height: 14), flipped: false) { _ in
            for (i, stripe) in stripes().enumerated() {
                (state == .alert ? red : NSColor.black.withAlphaComponent(i < lit ? 1 : 0.35)).setFill()
                stripe.fill()
            }
            if let lock { lock.draw(in: NSRect(x: 18.5, y: 0, width: 7.5, height: 9)) }
            return true
        }
        // Template unless red, so the system tints it for light/dark menu bars (alpha carries dim vs lit).
        img.isTemplate = state != .alert
        return img
    }
}

private final class ClickTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}
