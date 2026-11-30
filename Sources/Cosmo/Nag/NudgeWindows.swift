import AppKit
import SwiftUI

struct NudgeButton: Identifiable {
    let id = UUID()
    var title: String
    var primary = false
    var action: () -> Void
}

/// What a bubble or sticky card says. `timer` counts up from a date ("YouTube · 47:12") or, with `countdown`, down to it.
struct NudgeContent {
    var sticky = false
    var mascot: MascotState = .alert
    var label: String?
    var bundleId: String?
    var timer: Date?
    var countdown = false
    var text: String
    var buttons: [NudgeButton] = []
    /// "It's a break" picker (minutes → action), shown as a menu button.
    var breaks: ((Int) -> Void)?
    var tint: Color = Theme.red
}

/// Small non-activating panel under the menu bar icon. A bubble hides itself after 8s; a sticky card stays until answered.
final class NudgeController {
    private let panel = FloatingPanel(size: NSSize(width: 320, height: 150), level: .statusBar)
    private let anchor: () -> NSRect?
    private var hide: DispatchWorkItem?
    private(set) var current: NudgeContent?

    init(anchor: @escaping () -> NSRect?) {
        self.anchor = anchor
        panel.allowsKey = false
    }

    var isSticky: Bool { panel.isVisible && current?.sticky == true }

    func show(_ c: NudgeContent) {
        current = c
        hide?.cancel()
        let h: CGFloat = c.sticky || c.breaks != nil ? 168 : 132
        panel.host(NudgeView(content: c, close: { [weak self] in self?.close() }).frame(width: 320, height: h))
        let screen = FloatingPanel.activeScreen.visibleFrame
        let f = anchor() ?? NSRect(x: screen.maxX - 60, y: screen.maxY, width: 24, height: 0)
        let x = min(max(f.midX - 160, screen.minX + 8), screen.maxX - 328)
        panel.setFrame(NSRect(x: x, y: f.minY - h - 6, width: 320, height: h), display: true)
        panel.present(key: false)
        if !c.sticky {
            let w = DispatchWorkItem { [weak self] in self?.close() }
            hide = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 8, execute: w)
        }
        Debug.snapshotIfRequested(panel, key: "snapshotNudge")
    }

    func close() {
        hide?.cancel()
        current = nil
        panel.orderOut(nil)
    }
}

private struct NudgeView: View {
    let content: NudgeContent
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MascotView(state: content.mascot, scale: 3)
            VStack(alignment: .leading, spacing: 8) {
                if let label = content.label { header(label) }
                Text(content.text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    ForEach(content.buttons) { b in
                        Button(b.title) { close(); b.action() }   // close first: the action may show the next card
                            .buttonStyle(CosmoButtonStyle(kind: b.primary ? .primary : .plain, height: 28, fontSize: 12))
                    }
                    if let pick = content.breaks {
                        Menu("It's a break") {
                            ForEach([10, 15, 30], id: \.self) { m in Button("\(m) min") { close(); pick(m) } }
                        }
                        .menuStyle(.button).fixedSize()
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(width: 320, alignment: .leading)
        .background { AuroraBackground().opacity(0.5) }
        .clipShape(RoundedRectangle(cornerRadius: 18))
        .cosmoGlass()
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(content.tint.opacity(0.5)))
        .shadow(color: .black.opacity(0.45), radius: 20, y: 10)
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
        .font(Theme.mono(14, .bold)).foregroundStyle(content.tint).lineLimit(1)
    }

    private static func icon(_ bundleId: String?) -> NSImage? {
        guard let id = bundleId, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
