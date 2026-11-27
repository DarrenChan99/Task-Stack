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
    private var calendar: CalendarService!
    private var lockIn: LockInController!
    private var agents: AgentRunner!

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            store = try UserDefaults.standard.string(forKey: "db").map { try Store(path: $0) } ?? Store.appDefault()
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }
        let args = UserDefaults.standard
        model = AppModel(store: store)
        if UserDefaults.standard.bool(forKey: "seed") { model.seedSamples() }
        model.showSettings = UserDefaults.standard.bool(forKey: "settings")
        panel = PanelController(content: PanelRootView(model: model))
        status = StatusItemController { [weak self] in self?.panel.toggle() }
        panel.anchor = { [weak self] in self?.status.buttonFrame }
        model.onPanelHeight = { [weak self] in self?.panel.fit(height: $0) }
        model.onClosePanel = { [weak self] in if self?.panel.pinned == false { self?.panel.close() } }   // a pinned (L3) panel stays
        calendar = CalendarService(store: store)
        model.calendar = calendar
        calendar.onChange = { [weak self] in self?.refreshEvents() }
        Task { await calendar.requestAccess() }
        capture = CaptureController(store: store, calendar: calendar)
        model.onCapture = { [weak self] in self?.capture.open() }
        model.onAddText = { [weak self] in self?.capture.save($0) }
        nags = NagScheduler(store: store, model: model, status: status, panel: panel)
        model.onSnooze = { [weak self] item in item.id.map { self?.nags.snooze($0) } }
        model.onItemsChanged = { [weak self] in self?.nags?.tick() }
        lockIn = LockInController(store: store)
        nags.lockIn = lockIn
        lockIn.onDrift = { [weak self] in self?.nags.drift($0) }
        lockIn.onChange = { [weak self] in self?.syncLockIn() }
        model.onToggleLockIn = { [weak self] in self?.lockIn.toggle() }
        model.onLockInSettingsChanged = { [weak self] in self?.lockIn.refresh() }
        syncLockIn()
        lockIn.start()
        agents = AgentRunner(store: store, classifier: lockIn.classifier)
        model.agents = agents
        agents.start()
        nags.tick()
        Debug.iconSheetIfRequested()
        if !args.bool(forKey: "openPanel"), args.string(forKey: "captureText") == nil { ActivityMonitor.explainOnce() }

        if let text = args.string(forKey: "captureText") {
            capture.listenOnOpen = false
            capture.open()
            capture.model.text = text
            if args.bool(forKey: "captureSubmit") { capture.submit() }
            Debug.snapshotIfRequested(capture.window)
        } else if args.bool(forKey: "openPanel") {
            panel.show()
            Debug.snapshotIfRequested(panel.panel)
        }
    }

    private func syncLockIn() {
        model.lockedIn = lockIn.isOn
        status.locked = lockIn.isOn
    }

    /// Today through the Coming-up horizon; Week reads the same list.
    private func refreshEvents() {
        let start = Calendar.current.startOfDay(for: .now)
        model.events = calendar.events(from: start, to: Calendar.current.date(byAdding: .day, value: TodayGrouping.comingUpDays + 1, to: start)!)
    }

    /// Opening Cosmo again from Applications, Spotlight or Finder while it's running shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }
}
