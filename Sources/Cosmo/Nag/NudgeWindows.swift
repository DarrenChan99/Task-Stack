import AppKit
import SwiftUI

struct NudgeButton: Identifiable {
    let id = UUID()
    var title: String
    var primary = false
    var action: () -> Void
}

/// What a reminder card says. `timer` counts up from a date ("YouTube · 47:12") or, with `countdown`, down to it.
struct NudgeContent {
    var mascot: MascotState = .alert
    var label: String?
    var bundleId: String?
    var timer: Date?
    var countdown = false
    var text: String
    var buttons: [NudgeButton] = []
    /// "Take a break" (minutes → action), shown as a row of 10/15/30 buttons.
    var breaks: ((Int) -> Void)?
    var tint: Color = Theme.red
    /// Shows a calendar instead of the buttons; Move calls this with the picked day.
    var pickDate: ((Date) -> Void)?
    var pickInitial = Date.now
    var pickCancel: (() -> Void)?
}

/// Non-activating card under the menu bar icon (or the top-right of the screen you're on). It stays up until one of
/// its buttons is pressed, or Cosmo closes it (back on task, the drift card takes over); clicking elsewhere never hides it.
final class NudgeController {
    static let width: CGFloat = 360
    /// Clear space around the card inside the panel, so its shadow isn't clipped into a hard dark edge.
    static let margin: CGFloat = 24
    private let panel = FloatingPanel(size: NSSize(width: 408, height: 200), level: .statusBar)
    private let anchor: () -> NSRect?
    private(set) var current: NudgeContent?

    init(anchor: @escaping () -> NSRect?) {
        self.anchor = anchor
        panel.allowsKey = false
        panel.hasShadow = false   // the card draws its own; the window shadow traced the clear margin as a box
    }

    func show(_ c: NudgeContent) {
        current = c
        let m = Self.margin
        let view = NudgeView(content: c, close: { [weak self] in self?.close() }).frame(width: Self.width).padding(m)
        // The panel's hosting view doesn't size itself (sizingOptions = []), so measure the card as tall as its text needs.
        let size = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: Self.width + 2 * m, height: 2000))
        panel.host(view)
        let screen = FloatingPanel.activeScreen
        let vf = screen.visibleFrame
        // Under the icon when it's on the screen you're using; else that screen's top-right corner.
        let icon = anchor().flatMap { screen.frame.contains(NSPoint(x: $0.midX, y: $0.midY)) ? $0 : nil }
        let cardTop = (icon?.minY ?? vf.maxY) - 6
        let midX = icon?.midX ?? vf.maxX - Self.width / 2 - 8
        let x = min(max(midX - size.width / 2, vf.minX + 8 - m), vf.maxX - 8 + m - size.width)
        panel.setFrame(NSRect(x: x, y: cardTop + m - size.height, width: size.width, height: size.height), display: true)
        // Picking a date is the user's own doing, so that card may take clicks and keys; the rest never steal focus.
        panel.allowsKey = c.pickDate != nil
        panel.present(key: c.pickDate != nil)
        Debug.snapshotIfRequested(panel, key: "snapshotNudge")
    }

    /// The card's rect on screen while it's up, so a second card can sit below it.
    var cardRect: NSRect? { panel.isVisible ? panel.frame.insetBy(dx: Self.margin, dy: Self.margin) : nil }

    func close() {
        current = nil
        panel.orderOut(nil)
    }
}

private struct NudgeView: View {
    let content: NudgeContent
    let close: () -> Void
    @State private var picked: Date?

    /// A card with nothing to answer still needs a way to put it away.
    private var buttons: [NudgeButton] {
        content.buttons.isEmpty && content.breaks == nil ? [NudgeButton(title: "Got it", primary: true) {}] : content.buttons
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                MascotView(state: content.mascot, scale: 3)
                VStack(alignment: .leading, spacing: 4) {
                    if let label = content.label { header(label) }
                    Text(content.text).font(.system(size: 14, weight: .medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if let pick = content.pickDate {
                DatePicker("", selection: Binding { picked ?? content.pickInitial } set: { picked = $0 },
                           in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                    .datePickerStyle(.graphical).labelsHidden().frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    Button("Cancel") { close(); content.pickCancel?() }.buttonStyle(CosmoButtonStyle(kind: .plain, height: 34, fontSize: 13, fill: true))
                    Button("Move") { close(); pick(picked ?? content.pickInitial) }
                        .buttonStyle(CosmoButtonStyle(kind: .primary, height: 34, fontSize: 13, fill: true))
                }
            } else {
            VStack(spacing: 6) {
                ForEach(buttons) { b in
                    Button { close(); b.action() } label: { Text(b.title).lineLimit(1).truncationMode(.tail) }   // close first: the action may show the next card
                        .buttonStyle(CosmoButtonStyle(kind: b.primary ? .primary : .normal, height: 34, fontSize: 13, fill: true))
                }
                if let pick = content.breaks {
                    HStack(spacing: 6) {
                        Text("Break").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim)
                        ForEach([10, 15, 30], id: \.self) { m in
                            Button("\(m) min") { close(); pick(m) }
                                .buttonStyle(CosmoButtonStyle(kind: .plain, height: 30, fontSize: 12, fill: true))
                        }
                    }
                }
            }
            }
        }
        .padding(16)
        .reminderCard(18, tint: content.tint)
    }

    private func header(_ label: String) -> some View {
        HStack(spacing: 6) {
            if let icon = Self.icon(content.bundleId) { Image(nsImage: icon).resizable().frame(width: 16, height: 16) }
            if let t = content.timer {
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let s = max(0, Int(content.countdown ? t.timeIntervalSince(ctx.date) : ctx.date.timeIntervalSince(t)))
                    Text("\(label) · \(String(format: "%d:%02d", s / 60, s % 60))")
                }
            } else {
                Text(label)
            }
        }
        .font(Theme.mono(14, .bold)).foregroundStyle(content.tint).lineLimit(1).truncationMode(.middle)
    }

    private static func icon(_ bundleId: String?) -> NSImage? {
        guard let id = bundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
