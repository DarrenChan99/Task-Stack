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
    /// Track A hint: the stripes tint amber while you're on an off-task app (not locked in).
    var hint = false { didSet { if hint != oldValue { render() } } }
    var locked = false { didSet { if locked != oldValue { render() } } }
    /// Lock in meter: stripes fill bottom-up, left to right, with the level after the lock. nil = plain stripes.
    var meter: (fill: Double, level: Int, runMin: Int)? {
        didSet { if meter.map({ ($0.fill * 48).rounded() }) != oldValue.map({ ($0.fill * 48).rounded() }) || meter?.level != oldValue?.level { render() } }
    }

    /// Right-click (or ctrl-click) menu, built fresh each time so titles reflect state.
    var menu: (() -> NSMenu)?

    init(onClick: @escaping () -> Void) {
        let target = ClickTarget(onClick)
        self.clickTarget = target
        item.button?.target = target
        item.button?.action = #selector(ClickTarget.fire)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        set(.outline)
        target.onRight = { [weak self] in
            guard let self, let m = self.menu?() else { return }
            self.item.menu = m
            self.item.button?.performClick(nil)    // pops the menu attached to the item
            self.item.menu = nil                   // so a left click toggles the panel again
        }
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
        let m = locked ? meter : nil
        item.button?.image = Self.image(for: state, locked: locked, meter: m.map { ($0.fill, $0.level) }, hint: hint && !locked)
        item.button?.setAccessibilityLabel(!locked ? "Cosmo" : m.map { "Cosmo, locked in, \($0.runMin) minute run, level \($0.level)" } ?? "Cosmo, locked in")
    }

    // MARK: drawing

    /// Three vertical rounded stripes in a 16×14 box, x offset by `x`.
    nonisolated static func stripes(x: CGFloat = 0, y: CGFloat = 0) -> [NSBezierPath] {
        (0..<3).map { i in
            NSBezierPath(roundedRect: NSRect(x: x + CGFloat(i) * 6.5, y: y, width: 3, height: 14), xRadius: 1.5, yRadius: 1.5)
        }
    }

    /// nonisolated: NSImage may run the drawing handlers on any thread.
    nonisolated static func image(for state: IconState, locked: Bool = false, meter: (fill: Double, level: Int)? = nil, hint: Bool = false) -> NSImage {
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
        let amber = NSColor(red: 1, green: 0.72, blue: 0.25, alpha: 1)
        let lit = switch state { case .outline: 0; case .dot: 1; case .solid: 2; default: 3 }
        let lock = locked ? NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8, weight: .bold)) : nil
        // The meter replaces L1/L2 stripe-lighting; L3 (alert) still wins.
        let meter = state == .alert ? nil : meter
        let level = meter.flatMap { $0.level > 0 ? NSAttributedString(string: "\($0.level)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 9, weight: .heavy), .foregroundColor: NSColor.black,
        ]) : nil }
        let width: CGFloat = (lock == nil ? 16 : 26) + (level.map { 1 + ceil($0.size().width) } ?? 0)
        let img = NSImage(size: NSSize(width: width, height: 14), flipped: false) { _ in
            for (i, stripe) in stripes().enumerated() {
                if let meter {
                    NSColor.black.withAlphaComponent(0.35).setFill()
                    stripe.fill()
                    let f = min(max(meter.fill * 3 - Double(i), 0), 1)
                    guard f > 0 else { continue }
                    NSGraphicsContext.saveGraphicsState()
                    NSRect(x: stripe.bounds.minX, y: 0, width: stripe.bounds.width, height: 14 * f).clip()
                    NSColor.black.setFill()
                    stripe.fill()
                    NSGraphicsContext.restoreGraphicsState()
                } else {
                    (state == .alert ? red : hint ? amber.withAlphaComponent(i < lit ? 1 : 0.5) : NSColor.black.withAlphaComponent(i < lit ? 1 : 0.35)).setFill()
                    stripe.fill()
                }
            }
            if let lock { lock.draw(in: NSRect(x: 18.5, y: 0, width: 7.5, height: 9)) }
            level?.draw(at: NSPoint(x: 27, y: 0))
            return true
        }
        // Template unless red, so the system tints it for light/dark menu bars (alpha carries dim vs lit).
        img.isTemplate = state != .alert && !hint
        return img
    }
}

private final class ClickTarget: NSObject {
    let action: () -> Void
    var onRight: (() -> Void)?
    init(_ action: @escaping () -> Void) { self.action = action }
    @objc func run() { action() }
    @objc func fire() {
        let e = NSApp.currentEvent
        if e?.type == .rightMouseUp || e?.modifierFlags.contains(.control) == true { onRight?() } else { action() }
    }
}

/// A menu item that runs a closure (the target rides in representedObject, since `target` is weak).
func menuItem(_ title: String, key: String = "", _ block: @escaping () -> Void) -> NSMenuItem {
    let t = ClickTarget(block)
    let i = NSMenuItem(title: title, action: #selector(ClickTarget.run), keyEquivalent: key)
    i.target = t
    i.representedObject = t
    return i
}
