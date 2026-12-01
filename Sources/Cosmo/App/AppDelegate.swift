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
    private var triageSoon: DispatchWorkItem?
    private var sync: SyncController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            store = try UserDefaults.standard.string(forKey: "db").map { try Store(path: $0) } ?? Store.appDefault()
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }
        let args = UserDefaults.standard
        sync = SyncController(store: store, dbPath: args.string(forKey: "db"))
        sync.start()      // before anything reads: a newer copy from the other Mac loads first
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
        capture.focusCard = { [weak self] in self?.nags.takeover.focusIfVisible() ?? false }
        model.onSnooze = { [weak self] item in item.id.map { self?.nags.snooze($0) } }
        model.onItemsChanged = { [weak self] in self?.nags?.tick() }
        lockIn = LockInController(store: store)
        nags.lockIn = lockIn
        lockIn.onDrift = { [weak self] in self?.nags.drift($0) }
        lockIn.onChange = { [weak self] in self?.syncLockIn() }
        lockIn.onRun = { [weak self] run in
            guard let self else { return }
            self.model.lockRunMin = run.map { Int($0 / 60) }
            self.status.meter = run.map { r in
                let m = Meter.levelFill(run: r, fullMin: self.lockIn.meterFullMin)
                return (m.fill, m.level, Int(r / 60))
            }
        }
        model.onToggleLockIn = { [weak self] in self?.lockIn.toggle() }
        model.onLockInSettingsChanged = { [weak self] in self?.lockIn.refresh() }
        syncLockIn()
        lockIn.start()
        agents = AgentRunner(store: store, classifier: lockIn.classifier)
        model.agents = agents
        agents.onTriaged = { [weak self] in self?.refreshEvents() }
        agents.events = { [weak self] in self?.model.events ?? [] }
        agents.onCheckInDue = { [weak self] in
            guard let self, !self.model.showCheckIn else { return }
            self.model.openCheckIn()
            self.panel.show(pin: true, key: false)    // drops from the icon; Cosmo-initiated, so typing stays where it is
        }
        model.onSortEvent = { [weak self] e, kind in
            try? self?.store.setCalendarVerdict(CalendarVerdict(key: CalendarTriage.key(e.title), verdict: kind, source: .user))
            self?.refreshEvents()
        }
        model.onWeighEvent = { [weak self] e, weight in
            try? self?.store.setCalendarVerdict(CalendarVerdict(key: CalendarTriage.key(e.title), verdict: .deadline, source: .user,
                                                                weight: weight))
            self?.refreshEvents()
        }
        model.onCheckInDone = { [weak self] in self?.panel.unpin() }
        status.menu = { [weak self] in
            let m = NSMenu()
            guard let self else { return m }
            m.addItem(menuItem(self.lockIn.isOn ? "Unlock" : "Lock in") { [weak self] in self?.lockIn.toggle() })
            m.addItem(menuItem("Daily check-in") { [weak self] in self?.model.openCheckIn(); self?.panel.show() })
            m.addItem(menuItem("Capture…") { [weak self] in self?.capture.open() })
            m.addItem(menuItem("Settings…") { [weak self] in self?.model.showSettings = true; self?.panel.show() })
            m.addItem(.separator())
            m.addItem(menuItem("Relaunch Cosmo") { Self.relaunch() })
            m.addItem(menuItem("Quit Cosmo", key: "q") { NSApp.terminate(nil) })
            return m
        }
        agents.start()
        nags.tick()
        Debug.iconSheetIfRequested()
        nags.demoNudgeIfRequested()
        if !args.bool(forKey: "openPanel"), args.string(forKey: "captureText") == nil { ActivityMonitor.explainOnce() }

        if let text = args.string(forKey: "captureText") {
            capture.listenOnOpen = false
            capture.open()
            capture.model.text = text
            if args.bool(forKey: "captureSubmit") { capture.submit() }
            Debug.snapshotIfRequested(capture.window)
        } else if args.bool(forKey: "openPanel") {
            if args.bool(forKey: "checkIn") { model.openCheckIn() }
            panel.show()
            Debug.snapshotIfRequested(panel.panel)
        }
    }

    private func syncLockIn() {
        model.lockedIn = lockIn.isOn
        status.locked = lockIn.isOn
    }

    /// Start of this month (or week, if earlier) to +45 days, so Month's 5 rolling weeks see everything. Triage imports deadlines/tasks as Items, keeps the rest
    /// as context, and queues unknowns for the sorter (10s debounce, model only).
    private func refreshEvents() {
        guard let agents else { return }      // calendar access can answer before launch finishes
        let cal = Calendar.current
        let events = calendar.events(from: min(cal.dateInterval(of: .month, for: .now)!.start, cal.dateInterval(of: .weekOfYear, for: .now)!.start),
                                     to: cal.date(byAdding: .day, value: 45, to: cal.startOfDay(for: .now))!)
        let ready = LocalModel.isDownloaded && store.agentEnabled(.calendar)
        guard let sorted = try? agents.triage.sort(events, store: store, modelReady: ready) else { model.events = events; return }
        model.events = sorted.context
        model.toSort = sorted.ask
        model.toWeigh = sorted.weigh
        if ready, !agents.triage.pending.isEmpty, triageSoon == nil {
            let work = DispatchWorkItem { [weak self] in
                self?.triageSoon = nil
                self?.agents.run(.calendar, manual: false)
            }
            triageSoon = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: work)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { sync?.write() }

    /// Opens a fresh copy a second after this one quits (terminate runs the sync write first).
    private static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    /// Opening Cosmo again from Applications, Spotlight or Finder while it's running shows the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel.show()
        return false
    }
}
