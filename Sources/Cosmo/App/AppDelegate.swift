import AppKit
import CosmoCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: Store!
    private var model: AppModel!
    private var status: StatusItemController!
    private var panel: PanelController!
    private var capture: CaptureController!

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
        capture = CaptureController(store: store)
        model.onCapture = { [weak self] in self?.capture.open() }

        let args = UserDefaults.standard
        if let text = args.string(forKey: "captureText") {
            capture.listenOnOpen = false
            capture.open()
            capture.model.text = text
            Debug.snapshotIfRequested(capture.window)
        } else if args.bool(forKey: "openPanel") {
            panel.show()
            Debug.snapshotIfRequested(panel.panel)
        }
    }
}
