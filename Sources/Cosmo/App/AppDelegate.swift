import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var status: StatusItemController!
    private var panel: PanelController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = PanelController(content: PanelRootView())
        status = StatusItemController { [weak self] in self?.panel.toggle() }
        panel.anchor = { [weak self] in self?.status.buttonFrame }
        if UserDefaults.standard.bool(forKey: "openPanel") { panel.show(); Debug.snapshotIfRequested(panel.panel) }
    }
}
