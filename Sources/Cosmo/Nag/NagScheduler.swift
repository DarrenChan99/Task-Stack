import AppKit
import CosmoCore

/// 30s timer + wake + data changes → NagEngine → banner / panel / takeover / decision card / icon.
final class NagScheduler {
    private let store: Store
    private let model: AppModel
    private let status: StatusItemController
    private let panel: PanelController
    private let banner = BannerNotifier()
    let takeover = TakeoverController()
    private var timer: Timer?
    private var ticking = false
    var lockIn: LockInController?
    private lazy var nudges = NudgeController(anchor: { [weak self] in self?.status.buttonFrame })
    private var nudgeState = Nudge.State()
    private var lapNotified = false
    /// After "Back to…" or "5 more min" the drift card stays down until this passes (then it repeats).
    private var driftQuietUntil = Date.distantPast

    init(store: Store, model: AppModel, status: StatusItemController, panel: PanelController) {
        self.store = store
        self.model = model
        self.status = status
        self.panel = panel
        banner.onAction = { [weak self] id, action in
            guard let self else { return }
            switch action {
            case "done": self.done(id)
            case "snooze": self.snooze(id)
            default: self.panel.show()
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Debug.fast ? 1 : 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    var settings: NagSettings {
        NagSettings(push: (try? store.setting("push")).flatMap(Double.init) ?? 1, timeScale: Debug.fast ? 1.0 / 60 : 1)
    }

    func tick() {
        guard !ticking else { return }   // our own writes trigger the observer, which calls tick again
        ticking = true
        defer { ticking = false }
        let now = Date.now
        lockIn?.refresh(now: now)
        guard var items = try? store.activeItems() else { return }
        let checked = (try? store.habitChecks(day: Store.dayKey(now))) ?? []
        let actions = NagEngine.evaluate(items, checkedHabits: checked, now: now, settings: settings)

        var deliveries: [(Int64, Delivery)] = []
        try? store.db.write { db in
            for action in actions {
                switch action {
                case let .update(id, level, next):
                    try db.execute(sql: "UPDATE item SET nagLevel = ?, nextNagAt = ? WHERE id = ?", arguments: [level, next, id])
                    if let i = items.firstIndex(where: { $0.id == id }) {
                        items[i].nagLevel = level
                        items[i].nextNagAt = next
                    }
                case let .deliver(id, d): deliveries.append((id, d))
                }
            }
        }
        for (id, delivery) in deliveries {
            guard let item = items.first(where: { $0.id == id }) else { continue }
            switch delivery {
            case .banner: banner.post(item, now: now)
            case .panel: panel.show(pin: true, key: false)
            case .takeover: takeover.show(.takeover, item: item, workLeftMin: workLeft(items, now), actions: cardActions(id))
            case .decision: takeover.show(.decision, item: item, workLeftMin: workLeft(items, now), actions: cardActions(id))
            }
        }
        takeover.closeIfResolved(items)
        updateIcon(items, now: now)
        nudge(now)
    }

    private func workLeft(_ items: [Item], _ now: Date) -> Int {
        TodayGrouping.group(items, now: now).workLeftMin(checkedHabits: model.checkedToday)
    }

    private func updateIcon(_ items: [Item], now: Date) {
        let forced = UserDefaults.standard.object(forKey: "icon") != nil ? UserDefaults.standard.integer(forKey: "icon") : nil
        let level = forced ?? NagEngine.iconLevel(items)
        if level < 3, !model.showCheckIn { panel.unpin() }   // the check-in stays until answered
        switch level {
        case 0: status.set(.outline)
        case 1: status.set(.dot)
        case 2: status.set(.solid)
        case 3: status.set(.alert)
        default:
            let due = items.filter { $0.nagLevel >= 4 && $0.completedAt == nil }
                .compactMap { NagEngine.dueTime($0, now: now, calendar: .current) }.min() ?? now
            status.set(.counter(minutes: max(0, Int(now.timeIntervalSince(due) / 60))))
        }
    }

    // MARK: Nudges (adaptive reminders)

    /// Track A (not locked in) and Track B (locked in, before the takeover): hint, bubble, sticky card. Also the positive bubbles.
    func nudge(_ now: Date = .now) {
        guard let lockIn else { return }
        let items = (try? store.activeItems()) ?? []
        let scale = settings.timeScale
        let bedtime = (try? store.setting("bedtimeHour")).flatMap { $0 }.flatMap(Int.init) ?? 23
        let hour = Calendar.current.component(.hour, from: now)
        let quiet = hour >= bedtime || hour < 6   // same gate as Nudge.evaluate, for the positive bubbles too
        if !quiet, nudgeState.breakJustEnded(now: now) {
            nudges.show(NudgeContent(mascot: .talk, text: "Break's over. Ready to get back to it?", buttons: [backButton(items, now)], tint: Theme.green))
        }
        if let run = lockIn.run, run >= lockIn.meterFullMin * 60 {
            if !lapNotified, !quiet {
                lapNotified = true
                nudges.show(NudgeContent(mascot: .work, text: "Lap done. \(Int(lockIn.meterFullMin)) minutes locked in.", tint: Theme.green))
            }
        } else { lapNotified = false }

        var ctx = Nudge.Context()
        ctx.push = settings.push
        ctx.scale = scale
        ctx.bedtimeHour = bedtime
        ctx.workLeft = workLeft(items, now) > 0
        ctx.runwayDays = items.filter { $0.kind == .deadline && $0.isKey }.compactMap(\.dueAt)
            .map { Calendar.current.dateComponents([.day], from: now, to: $0).day ?? 0 }.filter { $0 >= 0 }.min()
        ctx.keyRunway = (ctx.runwayDays ?? 99) <= 7
        ctx.inWindow = LockIn.windowEnd(schedules: (try? store.lockInSchedules()) ?? [], now: now) != nil
        ctx.freeDay = Calendar.current.isDateInWeekend(now) && (ctx.runwayDays ?? 99) > 3
        let segs = (try? store.segments(from: now.addingTimeInterval(-2 * 3600), to: now)) ?? []
        let r = Nudge.evaluate(segs, now: now, lockedIn: lockIn.isOn, ctx: ctx, state: nudgeState)
        status.hint = r != nil && !lockIn.isOn
        guard let r else {
            if nudgeState.fired != nil, nudges.current?.mascot == .alert { nudges.close() }
            nudgeState.fired = nil
            return
        }
        guard r.stage != nudgeState.fired else { return }
        nudgeState.fired = r.stage
        let mins = Int(r.streak / 60 / scale)
        let left = ctx.workLeft ? "\(Fmt.duration(workLeft(items, now))) of work left." : "A deadline is close."
        let sticky: Bool
        let text: String
        switch r.stage {
        case .hint: return
        case .takeover: nudges.close(); return                        // the drift card takes over
        case .bubble where lockIn.isOn: (sticky, text) = (false, "That's \(r.label) while you're locked in.")
        case .bubble: (sticky, text) = (false, "\(mins) min on \(r.label). \(left)")
        case .sticky: (sticky, text) = (true, "\(mins) min off task. \(left)")
        }
        var buttons = [backButton(items, now)]
        if let n = nudgeState.snoozeLeft(now: now) {
            buttons.append(NudgeButton(title: "\(n) more min") { [weak self] in
                self?.nudgeState.snooze(now: .now, scale: scale)
                self?.nudgeState.fired = nil
            })
        }
        // Always offer it: a textbook site the model got wrong is remembered as work from then on.
        buttons.append(NudgeButton(title: "This is work") { [weak self] in
            self?.nudgeState.fired = nil
            self?.lockIn?.markAsWork(.init(label: r.label, minutes: 0, key: r.key, title: r.title))
        })
        nudges.show(NudgeContent(label: r.label, bundleId: r.bundleId, timer: now.addingTimeInterval(-r.streak), text: text,
                                 buttons: buttons, breaks: sticky ? { [weak self] m in self?.startBreak(m) } : nil))
    }

    /// -demoNudge sticky|break|lap: show that card at launch (with -snapshotNudge PATH to render it).
    func demoNudgeIfRequested() {
        let now = Date.now
        switch UserDefaults.standard.string(forKey: "demoNudge") {
        case "sticky":
            nudges.show(NudgeContent(label: "YouTube", bundleId: "com.google.Chrome", timer: now.addingTimeInterval(-1460),
                                     text: "24 min off task. 3h 20m of work left.",
                                     buttons: [NudgeButton(title: "Back to Write the history essay on the Industrial Revolution", primary: true) {},
                                               NudgeButton(title: "5 more min") {}],
                                     breaks: { [weak self] m in self?.startBreak(m) }))
        case "break": startBreak(15)
        case "lap": nudges.show(NudgeContent(mascot: .work, text: "Lap done. 50 minutes locked in.", tint: Theme.green))
        default: break
        }
    }

    private func backButton(_ items: [Item], _ now: Date) -> NudgeButton {
        let g = TodayGrouping.group(items, now: now)
        let focus = g.focus.first ?? g.tasks.first
        return NudgeButton(title: focus.map { "Back to \($0.title)" } ?? "Back to work", primary: true) { [weak self] in self?.panel.show() }
    }

    private func startBreak(_ minutes: Int) {
        nudgeState.startBreak(minutes: minutes, now: .now, scale: settings.timeScale)
        status.hint = false
        guard let until = nudgeState.breakUntil else { return }
        // Hide just tucks the card away; the timer keeps running and "Break's over" comes up when it ends.
        nudges.show(NudgeContent(mascot: .sleep, label: "Break", timer: until, countdown: true,
                                 text: "Enjoy it. I'll tell you when it's over.",
                                 buttons: [NudgeButton(title: "Hide", primary: true) {},
                                           NudgeButton(title: "End break now") { [weak self] in
                                     self?.nudgeState.breakUntil = nil
                                     self?.nudgeState.fired = nil
                                 }], tint: Theme.green))
    }

    // MARK: Lock in drift

    /// Every drift evaluation. Off task while locked in → the drift card (live minutes), repeating every 10 min.
    func drift(_ d: DriftDetector.Drift?) {
        model.drifting = d != nil
        nudge()
        guard let d else { return takeover.closeDrift() }
        let now = Date.now
        guard now >= driftQuietUntil, let items = try? store.activeItems() else { return }
        let g = TodayGrouping.group(items, now: now)
        let focus = g.focus.first ?? g.prep.first { $0.completedAt == nil } ?? g.tasks.first
        let scale = Debug.fast ? 30.0 / 600 : 1
        takeover.showDrift(d, workLeftMin: workLeft(items, now), focus: focus, actions: DriftActions(
            back: { [weak self] in
                self?.driftQuietUntil = .now.addingTimeInterval(600 * scale)
                self?.takeover.closeDrift()
                self?.panel.show()
            },
            snooze: { [weak self] in
                self?.driftQuietUntil = .now.addingTimeInterval(300 * scale)
                self?.takeover.closeDrift()
            },
            isWork: { [weak self] in
                guard let self else { return }
                let shown = self.takeover.shownDrift
                self.takeover.closeDrift()
                self.lockIn?.markAsWork(shown)
            }))
    }

    // MARK: actions (banner, takeover, decision card, Today hover)

    private func update(_ id: Int64, _ change: (Item) -> Item) {
        guard let item = try? store.item(id) else { return }
        try? store.save(change(item))
        banner.clear(id)
        tick()
    }

    func done(_ id: Int64) {
        try? store.complete(id, at: .now)
        banner.clear(id)
        takeover.close(id)
        tick()
    }

    func snooze(_ id: Int64) {
        takeover.close(id)
        update(id) { NagEngine.snooze($0, now: .now, settings: settings) }
    }

    private func cardActions(_ id: Int64) -> NagCardActions {
        NagCardActions(
            done: { [weak self] in self?.done(id) },
            snooze: { [weak self] in self?.snooze(id) },
            doItNow: { [weak self] in
                guard let self else { return }
                self.takeover.close()
                self.update(id) { NagEngine.doItNow($0, now: .now, settings: self.settings) }
                self.panel.show()
            },
            reschedule: { [weak self] date in
                self?.takeover.close()
                self?.update(id) { NagEngine.reschedule($0, to: date) }
            },
            split: { [weak self] in self?.split(id) },
            drop: { [weak self] in
                guard let self else { return }
                self.takeover.close()
                self.model.delete([id])
                self.banner.clear(id)
                self.panel.show()
                self.tick()
            })
    }

    /// ponytail: splits into two halves by estimate; the LLM will plan real sub-steps post-MVP.
    private func split(_ id: Int64) {
        guard let item = try? store.item(id) else { return }
        takeover.close()
        for part in 1...2 {
            var piece = Item(kind: item.kind, title: "\(item.title) (\(part)/2)", notes: item.notes, isFocus: item.isFocus,
                             estimateMin: max(5, item.estimateMin / 2), dueAt: item.dueAt, createdAt: .now)
            try? store.insert(&piece)
        }
        model.delete([id])
        panel.show()
        tick()
    }
}
