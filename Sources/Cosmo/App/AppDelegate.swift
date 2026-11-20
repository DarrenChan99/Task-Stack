import AppKit
import CosmoCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var store: Store!
    private var model: AppModel!
    private var status: StatusItemController!
    private var panel: PanelController!
    private var capture: CaptureController!
    private var nags: NagScheduler!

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
        model.showSettings = UserDefaults.standard.bool(forKey: "settings")
        panel = PanelController(content: PanelRootView(model: model))
        status = StatusItemController { [weak self] in self?.panel.toggle() }
        panel.anchor = { [weak self] in self?.status.buttonFrame }
        model.onPanelHeight = { [weak self] in self?.panel.fit(height: $0) }
        model.onClosePanel = { [weak self] in if self?.panel.pinned == false { self?.panel.close() } }   // a pinned (L3) panel stays
        capture = CaptureController(store: store)
        model.onCapture = { [weak self] in self?.capture.open() }
        model.onAddText = { [weak self] in self?.capture.save($0) }
        nags = NagScheduler(store: store, model: model, status: status, panel: panel)
        model.onSnooze = { [weak self] item in item.id.map { self?.nags.snooze($0) } }
        model.onItemsChanged = { [weak self] in self?.nags?.tick() }
        nags.tick()
        Debug.iconSheetIfRequested()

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

    /// Opening Cosmo again from Applications, Spotlight or Finder while it's running shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }
}
