import AppKit
import CosmoCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: Store!
    private var model: AppModel!
    private var status: StatusItemController!
    private var panel: PanelController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            store = try UserDefaults.standard.string(forKey: "db").map { try Store(path: $0) } ?? Store.appDefault()
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }
        model = AppModel(store: store)
        if UserDefaults.standard.bool(forKey: "seed") { model.seedSamples() }
        panel = PanelController(content: PanelRootView(model: model))
        status = StatusItemController { [weak self] in self?.panel.toggle() }
        panel.anchor = { [weak self] in self?.status.buttonFrame }
        if UserDefaults.standard.bool(forKey: "openPanel") { panel.show(); Debug.snapshotIfRequested(panel.panel) }
    }
}
