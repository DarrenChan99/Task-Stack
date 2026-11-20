import AppKit
import CosmoCore
import SwiftUI

/// Levels 4 and the decision card: borderless card centred on the active screen, above everything,
/// dismissed only through its buttons.
final class TakeoverController {
    enum Kind { case takeover, decision }
    private let panel = FloatingPanel(size: NSSize(width: 400, height: 420),
                                      level: NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1))
    private(set) var current: (id: Int64, kind: Kind)?

    init() { panel.hasShadow = false }

    func show(_ kind: Kind, item: Item, workLeftMin: Int, actions: NagCardActions) {
        // A decision card waits for an answer; a takeover for another item doesn't replace it.
        if let current, current.kind == .decision, kind == .takeover, current.id != item.id { return }
        current = (item.id!, kind)
        let view: AnyView = switch kind {
        case .takeover: AnyView(TakeoverCard(item: item, workLeftMin: workLeftMin, actions: actions))
        case .decision: AnyView(DecisionCardView(item: item, actions: actions))
        }
        panel.host(view.frame(width: 400, height: 420))
        let screen = FloatingPanel.activeScreen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: screen.midX - 200, y: screen.midY - 210))
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        Debug.snapshotIfRequested(panel, key: "snapshotTakeover")
    }

    func close() {
        current = nil
        panel.orderOut(nil)
    }

    /// Close only if the card belongs to this item; acting on another item leaves it up.
    func close(_ id: Int64) {
        if current?.id == id { close() }
    }

    /// Close if the item it shows has been dealt with elsewhere (done in the panel, snoozed from the banner).
    func closeIfResolved(_ items: [Item]) {
        guard let current else { return }
        let item = items.first { $0.id == current.id }
        let stillDue = item.map { $0.completedAt == nil && $0.deletedAt == nil && $0.nagLevel >= (current.kind == .decision ? 1 : 4) } ?? false
        if !stillDue { close() }
    }
}

struct NagCardActions {
    var done: () -> Void
    var snooze: () -> Void
    var doItNow: () -> Void
    var reschedule: (Date) -> Void
    var split: () -> Void
    var drop: () -> Void
}

struct TakeoverCard: View {
    let item: Item
    let workLeftMin: Int
    let actions: NagCardActions

    var body: some View {
        VStack(spacing: 14) {
            MascotView(state: .alert, scale: 6)
            Text(item.title).font(.system(size: 20, weight: .semibold)).lineLimit(1).truncationMode(.tail)
            if let due = NagEngine.dueTime(item, now: .now, calendar: .current) {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text("\(Fmt.duration(max(0, Int(ctx.date.timeIntervalSince(due) / 60)))) late")
                        .font(Theme.mono(34, .bold)).foregroundStyle(Theme.red)
                }
            }
            if workLeftMin > 0 {
                (Text("You still have ") + Text(Fmt.duration(workLeftMin)).bold().foregroundColor(Theme.red) + Text(" of work."))
                    .font(.system(size: 15))
            }
            VStack(spacing: 8) {
                Button("Done", action: actions.done).buttonStyle(CosmoButtonStyle(kind: .primary, height: 40, fill: true))
                HStack(spacing: 8) {
                    Button("Do it now", action: actions.doItNow).buttonStyle(CosmoButtonStyle(fill: true))
                    Button("Snooze", action: actions.snooze).buttonStyle(CosmoButtonStyle(kind: .plain, fill: true))
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 20)
        .frame(width: 360)
        .background { AuroraBackground().opacity(0.6) }
        .clipShape(RoundedRectangle(cornerRadius: 26))
        .cosmoGlass()
        .overlay(RoundedRectangle(cornerRadius: 26).strokeBorder(Theme.red.opacity(0.5)))
        .shadow(color: Theme.red.opacity(0.35), radius: 30)
        .shadow(color: .black.opacity(0.55), radius: 40, y: 30)
        .foregroundStyle(Theme.text)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
