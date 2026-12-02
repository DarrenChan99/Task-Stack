import AppKit

/// Menu bar icon: the Gauge, an open 270° dial (docs/design/ideas/src/MenuBarIcon2.html). States follow the nag ladder:
/// dim arc (nothing left) / bright arc (work left) at L0, one or two segments lit (L1, L2), the third segment red (L3, overdue),
/// red pill with the dial and live overdue minutes (L4). Locked in: a needle sweeps the lap, finished laps are dots in the gap.
nonisolated enum IconState: Equatable, Sendable {
    case outline, dot, solid, alert
    case counter(minutes: Int)
}

final class StatusItemController {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private(set) var state: IconState = .solid
    /// Track A hint: the dial turns amber while you're on an off-task app (not locked in).
    var hint = false { didSet { if hint != oldValue { render() } } }
    var locked = false { didSet { if locked != oldValue { render() } } }
    /// Anything left today: a bright arc instead of a dim one when nothing's due soon.
    var workLeft = true { didSet { if workLeft != oldValue { render() } } }
    /// Off task while locked in: the dial tips over and the lap sweep fades.
    var drifting = false { didSet { if drifting != oldValue { render() } } }
    /// Lock in meter: the needle sweeps the lap, `level` finished laps. nil = no needle.
    var meter: (fill: Double, level: Int, runMin: Int)? {
        didSet { if meter.map({ ($0.fill * 54).rounded() }) != oldValue.map({ ($0.fill * 54).rounded() }) || meter?.level != oldValue?.level { render() } }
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
        render()
    }

    private func render() {
        let m = locked ? meter : nil
        item.button?.image = Self.image(for: state, locked: locked, meter: m.map { ($0.fill, $0.level) }, hint: hint && !locked,
                                        workLeft: workLeft, drifting: drifting && locked)
        var label = "Cosmo"
        if state == .alert { label += ", something is overdue" }
        if case .counter(let min) = state { label += ", overdue \(min) minutes" }
        if locked { label += m.map { ", locked in, \($0.runMin) minute run, \($0.level) laps" } ?? ", locked in" }
        item.button?.setAccessibilityLabel(label)
    }

    // MARK: drawing

    nonisolated private static let r: CGFloat = 7.6, center = NSPoint(x: 11, y: 11.6), a0: CGFloat = 135, span: CGFloat = 270

    /// One stretch of the dial, in the HTML's coordinates (flipped image, y down, angles clockwise from 3 o'clock).
    nonisolated private static func arc(_ a1: CGFloat, _ a2: CGFloat, _ color: NSColor, width: CGFloat, alpha: CGFloat = 1) {
        let p = NSBezierPath()
        p.appendArc(withCenter: center, radius: r, startAngle: a1, endAngle: a2, clockwise: false)
        p.lineWidth = width
        p.lineCapStyle = .round
        color.withAlphaComponent(color.alphaComponent * alpha).setStroke()
        p.stroke()
    }

    /// Three segments, `lit` of them on; the third in `third` (red when overdue).
    nonisolated private static func segments(lit: Int, _ ink: NSColor, third: NSColor? = nil) {
        for i in 0..<3 {
            let a = a0 + CGFloat(i) * 90
            arc(a + 6, a + 84, i == 2 ? third ?? ink : ink, width: 2.2, alpha: i < lit ? 1 : 0.3)
        }
    }

    nonisolated private static func dot(_ p: NSPoint, _ radius: CGFloat, _ color: NSColor) {
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x - radius, y: p.y - radius, width: radius * 2, height: radius * 2)).fill()
    }

    /// Needle at the lap's progress; finished laps as dots (or a number past 3) in the opening at the bottom.
    nonisolated private static func needle(fill: Double, laps: Int, drifting: Bool, _ ink: NSColor) {
        NSGraphicsContext.saveGraphicsState()
        if drifting {
            let t = NSAffineTransform()
            t.translateX(by: center.x, yBy: center.y)
            t.rotate(byDegrees: 38)
            t.translateX(by: -center.x, yBy: -center.y)
            t.concat()
        }
        let fade: CGFloat = drifting ? 0.4 : 1
        let end = a0 + span * CGFloat(fill)
        arc(a0, a0 + span, ink, width: 2, alpha: 0.25)
        if fill > 0 { arc(a0, max(end, a0 + 4), ink, width: 2.2, alpha: fade) }
        let rad = end * .pi / 180
        let n = NSBezierPath()
        n.move(to: center)
        n.line(to: NSPoint(x: center.x + 4.6 * cos(rad), y: center.y + 4.6 * sin(rad)))
        n.lineWidth = 1.6
        n.lineCapStyle = .round
        ink.withAlphaComponent(ink.alphaComponent * fade).setStroke()
        n.stroke()
        dot(center, 1.3, ink)
        if laps > 3 {
            let t = NSAttributedString(string: "\(laps)", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 7, weight: .heavy),
                                                                      .foregroundColor: ink])
            t.draw(at: NSPoint(x: 11 - t.size().width / 2, y: 20.4 - t.size().height / 2))
        } else {
            for i in 0..<laps { dot(NSPoint(x: 11 + (CGFloat(i) - CGFloat(laps - 1) / 2) * 3.4, y: 20.4), 1, ink) }
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// nonisolated: NSImage may run the drawing handlers on any thread.
    nonisolated static func image(for state: IconState, locked: Bool = false, meter: (fill: Double, level: Int)? = nil, hint: Bool = false,
                                  workLeft: Bool = true, drifting: Bool = false) -> NSImage {
        let red = NSColor(red: 1, green: 0x5C / 255, blue: 0x6C / 255, alpha: 1)
        if case .counter(let m) = state {
            let text = NSAttributedString(string: "\(m)m", attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 11, weight: .bold), .foregroundColor: NSColor.white,
            ])
            let size = NSSize(width: 23 + ceil(text.size().width) + 7, height: 22)
            return NSImage(size: size, flipped: true) { r in
                red.setFill()
                NSBezierPath(roundedRect: NSRect(x: 0, y: 2, width: r.width, height: 18), xRadius: 9, yRadius: 9).fill()
                NSGraphicsContext.saveGraphicsState()
                let t = NSAffineTransform()
                t.translateX(by: 4, yBy: 3.2)
                t.scale(by: 0.7)
                t.concat()
                segments(lit: 2, .white)
                NSGraphicsContext.restoreGraphicsState()
                text.draw(at: NSPoint(x: 23, y: (r.height - text.size().height) / 2))
                return true
            }
        }
        let amber = NSColor(red: 1, green: 0.72, blue: 0.25, alpha: 1)
        let overdue = state == .alert
        // Template (system-tinted for light/dark bars, alpha carries dim vs lit) unless part of it is coloured;
        // then labelColor, which the drawing handler resolves against the menu bar's appearance each time it draws.
        let template = !overdue && !hint
        let ink: NSColor = template ? .black : hint ? amber : .labelColor
        let img = NSImage(size: NSSize(width: 22, height: 22), flipped: true) { _ in
            if locked, let meter {
                needle(fill: meter.fill, laps: meter.level, drifting: drifting, ink)
                if overdue { dot(NSPoint(x: 19.2, y: 3.2), 2.2, red) }
            } else {
                switch state {
                case .dot: segments(lit: 1, ink)
                case .solid: segments(lit: 2, ink)
                case .alert: segments(lit: 3, ink, third: red)
                default: arc(a0, a0 + span, ink, width: workLeft || hint ? 2.2 : 1.5, alpha: workLeft || hint ? 1 : 0.7)
                }
            }
            return true
        }
        img.isTemplate = template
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
