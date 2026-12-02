import AppKit
import CosmoCore
import SwiftUI

/// The Lock in drift card: borderless, centred on the active screen, above everything, dismissed only through its buttons.
final class TakeoverController {
    private let panel = FloatingPanel(size: NSSize(width: 440, height: 500),
                                      level: NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1))
    private let driftModel = DriftModel()
    /// What the drift card shows now (it updates live; buttons act on this, not the first drift).
    var shownDrift: DriftDetector.Drift { driftModel.drift }

    init() { panel.hasShadow = false }

    func showDrift(_ drift: DriftDetector.Drift, workLeftMin: Int, deadline: String?, actions: DriftActions) {
        let fresh = !panel.isVisible
        driftModel.drift = drift
        guard fresh else { return }
        panel.host(DriftCard(model: driftModel, workLeftMin: workLeftMin, deadline: deadline, actions: actions)
            .frame(width: 440, height: 500))   // clear margin around the 360 card
        let screen = FloatingPanel.activeScreen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: screen.midX - 220, y: screen.midY - 250))
        panel.present(key: false)
        Debug.snapshotIfRequested(panel, key: "snapshotTakeover")
    }

    /// ⌥Space while a card is up jumps into it instead of opening the pill.
    func focusIfVisible() -> Bool {
        guard panel.isVisible else { return false }
        panel.makeKey()
        return true
    }

    func closeDrift() { panel.orderOut(nil) }
}

@Observable final class DriftModel { var drift = DriftDetector.Drift(label: "", minutes: 0, key: "") }

struct DriftActions {
    var back: () -> Void
    var snooze: () -> Void
    var isWork: () -> Void
}

/// Level 4 for Lock in drift: what you're on and for how long (live), the work left, the nearest deadline, one way back.
struct DriftCard: View {
    let model: DriftModel
    let workLeftMin: Int
    let deadline: String?
    let actions: DriftActions

    var body: some View {
        VStack(spacing: 14) {
            MascotView(state: .alert, scale: 6)
            Text("\(model.drift.label) · \(Fmt.duration(max(1, model.drift.minutes)))")
                .font(Theme.mono(30, .bold)).foregroundStyle(Theme.red).lineLimit(1).minimumScaleFactor(0.6)
            if workLeftMin > 0 {
                (Text("You still have ") + Text(Fmt.duration(workLeftMin)).bold().foregroundColor(Theme.red) + Text(" of work."))
                    .font(.system(size: 15))
            }
            if let deadline { Text(deadline).font(.system(size: 14)).foregroundStyle(Theme.dim).multilineTextAlignment(.center) }
            VStack(spacing: 8) {
                Button("Back to work", action: actions.back)
                    .buttonStyle(CosmoButtonStyle(kind: .primary, height: 40, fill: true))
                HStack(spacing: 8) {
                    Button("5 more min", action: actions.snooze).buttonStyle(CosmoButtonStyle(kind: .plain, fill: true))
                    Button("This is work", action: actions.isWork).buttonStyle(CosmoButtonStyle(kind: .plain, fill: true))
                }
            }
        }
        .padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 20)
        .frame(width: 360)
        .reminderCard(26, tint: Theme.red)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
