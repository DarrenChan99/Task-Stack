import AppKit

/// Menu bar icon. States follow the nag ladder: outline (L0), red dot (L1), solid (L2),
/// solid red + pulse (L3), live minute counter (L4).
nonisolated enum IconState: Equatable, Sendable {
    case outline, dot, solid, alert
    case counter(minutes: Int)
}

final class StatusItemController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var pulse: Timer?
    private var pulseOn = true
    private(set) var state: IconState = .solid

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
        item.button?.image = Self.image(for: state)
        item.button?.setAccessibilityLabel("Cosmo")
    }

    // MARK: drawing

    /// `design/Mascot.html` tiger head, viewBox 0 0 20 18.
    nonisolated static func headPath() -> NSBezierPath {
        let p = NSBezierPath()
        p.move(to: NSPoint(x: 3, y: 7))
        p.line(to: NSPoint(x: 4, y: 2))
        p.line(to: NSPoint(x: 8, y: 5))
        p.line(to: NSPoint(x: 12, y: 5))
        p.line(to: NSPoint(x: 16, y: 2))
        p.line(to: NSPoint(x: 17, y: 7))
        p.curve(to: NSPoint(x: 10, y: 16), controlPoint1: NSPoint(x: 18, y: 11), controlPoint2: NSPoint(x: 15, y: 16))
        p.curve(to: NSPoint(x: 3, y: 7), controlPoint1: NSPoint(x: 5, y: 16), controlPoint2: NSPoint(x: 2, y: 11))
        p.close()
        return p
    }

    /// nonisolated: NSImage may run the drawing handlers on any thread.
    nonisolated static func image(for state: IconState) -> NSImage {
        let red = NSColor(red: 1, green: 0x5C / 255, blue: 0x6C / 255, alpha: 1)
        if case .counter(let m) = state {
            let text = NSAttributedString(string: "\(m)m", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white,
            ])
            let size = NSSize(width: ceil(text.size().width) + 12, height: 16)
            return NSImage(size: size, flipped: false) { r in
                red.setFill()
                NSBezierPath(roundedRect: r, xRadius: 8, yRadius: 8).fill()
                text.draw(at: NSPoint(x: 6, y: (r.height - text.size().height) / 2))
                return true
            }
        }
        let img = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            let head = headPath()
            switch state {
            case .outline, .dot:
                NSColor.labelColor.setStroke()
                head.lineWidth = 1.5
                head.stroke()
                if state == .dot {
                    red.setFill()
                    NSBezierPath(ovalIn: NSRect(x: 14.5, y: 11.5, width: 5.5, height: 5.5)).fill()
                }
            case .solid:
                NSColor.labelColor.setFill()
                head.fill()
            case .alert:
                red.setFill()
                head.fill()
            case .counter: break
            }
            return true
        }
        // Template only when the image has no color, so the system tints it for light/dark menu bars.
        img.isTemplate = state == .outline || state == .solid
        return img
    }
}

private final class ClickTarget: NSObject {
    let action: () -> Void
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func fire() { action() }
}
