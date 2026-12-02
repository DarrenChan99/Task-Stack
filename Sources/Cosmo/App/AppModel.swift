import CosmoCore
import Foundation
import GRDB
import Observation

/// UI state for the panel: live items from the store, selection, undo toast.
@Observable
final class AppModel {
    let store: Store
    private(set) var items: [Item] = []
    private(set) var checks: [String: Set<Int64>] = [:]   // day → checked habit ids
    var now = Date()
    var selection: Set<Int64> = []
    var selecting = false
    var toast: Toast?
    var showSettings = false
    var lockedIn = false
    /// Minutes of the unbroken on-task run while locked in (nil when off): "Locked in · 34m".
    var lockRunMin: Int?
    /// Daily focus goal (on-task minutes) behind the 🔥 day streak.
    var focusGoalMin = 120 { didSet { try? store.setSetting("focusGoalMin", String(focusGoalMin)); refreshFocus() } }
    /// Days in a row at the focus goal, and today's on-task minutes so far.
    private(set) var focus: (days: Int, todayMin: Int) = (0, 0)
    var drifting = false
    @ObservationIgnored var onToggleLockIn: () -> Void = {}
    @ObservationIgnored var agents: AgentRunner?
    @ObservationIgnored var onLockInSettingsChanged: () -> Void = {}
    /// Calendar events kept as context (meetings etc.) from the start of this month to +45 days; deadlines and tasks
    /// from the calendar are Items instead (CalendarTriage). Empty without calendar access.
    var events: [CalendarEvent] = []
    /// Calendar events Cosmo couldn't place: the "to sort" chip and the check-in's sort step.
    var toSort: [CalendarEvent] = []
    /// Calendar deadlines whose weight nobody knows yet: the check-in's "Is this a big deal?" step.
    var toWeigh: [CalendarEvent] = []
    var showCheckIn = false
    var checkInStep = CheckInStep.plan
    /// The user sorted an event in the check-in: store the verdict, re-read the calendar so it imports.
    @ObservationIgnored var onSortEvent: (CalendarEvent, CalendarKind) -> Void = { _, _ in }
    /// The user said how big a calendar deadline is (0…3): store it as their verdict, re-read the calendar.
    @ObservationIgnored var onWeighEvent: (CalendarEvent, Int) -> Void = { _, _ in }

    struct Toast: Equatable {
        var text: String
        var ids: [Int64]
        var id = UUID()
    }

    @ObservationIgnored private var observer: AnyDatabaseCancellable?
    @ObservationIgnored private var clock: Timer?
    @ObservationIgnored var onCapture: () -> Void = {}
    /// Through NagScheduler, so a card showing for it goes away too.
    @ObservationIgnored var onReschedule: (Int64, Date) -> Void = { _, _ in }
    @ObservationIgnored var onItemsChanged: () -> Void = {}
    @ObservationIgnored var onPanelHeight: (CGFloat) -> Void = { _ in }
    @ObservationIgnored var calendar: CalendarService?
    @ObservationIgnored var onClosePanel: () -> Void = {}
    /// Saves typed text through the same capture path as dictation.
    @ObservationIgnored var onAddText: (String) -> Void = { _ in }

    init(store: Store) {
        self.store = store
        observer = ValueObservation.tracking { db in
            (try Item.filter(Column("deletedAt") == nil).order(Column("id")).fetchAll(db),
             try Row.fetchAll(db, sql: "SELECT itemId, day FROM habitCheck").map { ($0["itemId"] as Int64, $0["day"] as String) })
        }
        .start(in: store.db, scheduling: .immediate) { error in
            NSLog("Cosmo observation error: \(error)")
        } onChange: { [weak self] items, rows in
            guard let self else { return }
            self.items = items
            self.checks = Dictionary(grouping: rows, by: \.1).mapValues { Set($0.map(\.0)) }
            self.onItemsChanged()
        }
        clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.now = .now; self?.refreshFocus() }
        }
        if let g = ((try? store.setting("focusGoalMin")) ?? nil).flatMap(Int.init) { focusGoalMin = g }
        refreshFocus()
    }

    func refreshFocus() {
        let segs = (try? store.segments(from: now.addingTimeInterval(-61 * 86_400), to: now)) ?? []
        focus = StatsQueries.focusStreak(segs, goalMin: focusGoalMin, now: now)
    }

    var todayKey: String { Store.dayKey(now) }
    var checkedToday: Set<Int64> { checks[todayKey] ?? [] }
    var groups: TodayGroups { TodayGrouping.group(items, now: now) }
    /// Dated items only: calendar deadlines are already items, meetings are Week/Month context.
    var upcoming: [UpcomingRow] { Upcoming.merge(comingUp: groups.comingUp, events: [], now: now) }

    func openCheckIn(at step: CheckInStep = .plan) {
        showSettings = false
        checkInStep = step
        showCheckIn = true
    }

    /// "Let's go", "Lock in now" or "Skip today": done for today.
    func finishCheckIn() {
        UserDefaults.standard.set(todayKey, forKey: "lastCheckIn")
        UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: "lastCheckInAt")
        showCheckIn = false
    }

    var mascotState: MascotState {
        let level = items.filter { $0.completedAt == nil }.map(\.nagLevel).max() ?? 0
        if level >= 3 { return .alert }
        if drifting { return .confused }
        if lockedIn { return .work }
        return groups.workLeftMin(checkedHabits: checkedToday) == 0 ? .sleep : .idle
    }

    /// Last 7 days ending today, oldest first.
    func streak(_ id: Int64) -> [Bool] {
        (0..<7).reversed().map { back in
            let day = Calendar.current.date(byAdding: .day, value: -back, to: now)!
            return checks[Store.dayKey(day)]?.contains(id) ?? false
        }
    }

    // MARK: actions

    func toggleDone(_ item: Item) {
        guard let id = item.id else { return }
        if item.kind == .habit {
            try? store.toggleHabit(id, day: todayKey)
        } else if item.completedAt == nil {
            try? store.complete(id, at: .now)
        } else {
            try? store.uncomplete(id)
        }
    }

    /// Prep block "Start": marks it begun (top of Prep); "Lock in" also turns Lock in on.
    func start(_ item: Item, lockIn: Bool = false) {
        var i = item
        if i.scheduledStart == nil { i.scheduledStart = .now; try? store.save(i) }
        if lockIn && !lockedIn { onToggleLockIn() }
    }

    /// "Stop prep" (prepMin 0) / "Resume prep" (back to automatic) on a commitment.
    func setPrepStopped(_ item: Item, _ stopped: Bool) {
        var i = item
        i.prepMin = stopped ? 0 : nil
        try? store.save(i)
    }

    func parent(of item: Item) -> Item? { item.prepParentId.flatMap { id in items.first { $0.id == id } } }

    func delete(_ ids: [Int64]) {
        guard !ids.isEmpty else { return }
        try? store.softDelete(ids, at: .now)
        let title = ids.count == 1 ? (items.first { $0.id == ids[0] }?.title ?? "item") : "\(ids.count) items"
        let toast = Toast(text: ids.count == 1 ? "Deleted “\(title)”" : "Deleted \(title)", ids: ids)
        self.toast = toast
        endSelection()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.toast == toast { self?.toast = nil }
        }
    }

    func undoDelete() {
        guard let toast else { return }
        try? store.restore(toast.ids)
        self.toast = nil
    }

    func reschedule(_ item: Item, to date: Date) { item.id.map { onReschedule($0, date) } }

    /// The editor's Save. A Key change on a calendar deadline is also kept as the user's verdict, so sync doesn't undo it.
    func edit(_ item: Item, title: String, due: Date?, estimate: Int, key: Bool) {
        if item.calendarEventId != nil, key != item.isKey {
            try? store.setCalendarVerdict(CalendarVerdict(key: CalendarTriage.key(item.title), verdict: .deadline, source: .user,
                                                          weight: key ? max(item.weight, Item.keyWeight) : 1))
        }
        try? store.edit(item, title: title, due: due, estimate: estimate, key: key)
    }

    // MARK: selection

    func toggleSelect(_ item: Item) {
        guard let id = item.id else { return }
        selecting = true
        if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
        if selection.isEmpty { selecting = false }
    }

    func endSelection() {
        selection = []
        selecting = false
    }

    var selectedItems: [Item] { items.filter { selection.contains($0.id ?? -1) } }

    func completeSelected() {
        for item in selectedItems where item.completedAt == nil {
            if item.kind == .habit, checkedToday.contains(item.id!) { continue }
            toggleDone(item)
        }
        endSelection()
    }

    func rescheduleSelected(to date: Date) {
        for item in selectedItems where Reschedule.allowed(item) { reschedule(item, to: date) }
        endSelection()
    }

    // MARK: debug

    func seedSamples() {
        let cal = Calendar.current
        func today(_ h: Int, _ m: Int = 0) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: .now)! }
        func inDays(_ d: Int) -> Date { cal.date(byAdding: .day, value: d, to: today(10))! }
        var samples = [
            Item(kind: .task, title: "Intake CAD v3", isFocus: true, estimateMin: 90),
            Item(kind: .task, title: "Inzo investor update: Nov metrics, hiring plan and the demo-day ask, plus a long tail to test truncation",
                 isFocus: true, estimateMin: 45, dueAt: today(21)),
            Item(kind: .task, title: "Order BG80 string reel", estimateMin: 10),
            Item(kind: .task, title: "Reply to FTC sponsor email", estimateMin: 15),
            Item(kind: .task, title: "Restring 3 rackets", estimateMin: 40, dueAt: inDays(1)),
            Item(kind: .habit, title: "Review Darren's SAT mock", estimateMin: 20, habitRule: "1234567@19:00"),
            Item(kind: .habit, title: "Footwork drills", estimateMin: 15, habitRule: "1234567"),
            Item(kind: .task, title: "Ship Inzo onboarding fix", estimateMin: 120, dueAt: inDays(3)),
            Item(kind: .task, title: "Weekly review", estimateMin: 20, dueAt: inDays(2)),
        ]
        samples[4].snoozeCount = 3
        samples[4].dueAt = today(23, 59)
        var footwork: Int64?
        for var s in samples {
            try? store.insert(&s)
            if s.title == "Footwork drills" { footwork = s.id }
        }
        // History for Stats: 0–3 done tasks per day over two weeks, footwork checked the last 5 days.
        for d in 1..<14 {
            for n in 0..<(d * 7 % 4) {
                var done = Item(kind: .task, title: "Done \(d).\(n)", estimateMin: 25, dueAt: inDays(-d))
                done.completedAt = inDays(-d)
                try? store.insert(&done)
            }
        }
        if let footwork {
            for d in 1...5 { try? store.toggleHabit(footwork, day: Store.dayKey(inDays(-d))) }
        }
        // Activity for Stats: a few focus/drift stretches per day this week.
        let plan: [(Double, Double, String, String, Verdict)] = [
            (9.5, 11, "Xcode", "Code", .on), (11, 11.6, "YouTube", "YouTube", .off), (13, 15, "Onshape", "CAD", .on),
            (16, 16.7, "Discord", "Chat", .neutral), (19, 21, "Canvas", "School", .on), (21, 21.5, "YouTube", "YouTube", .off),
        ]
        for d in 0..<5 {
            let day = cal.startOfDay(for: cal.date(byAdding: .day, value: -d, to: .now)!)
            for (i, p) in plan.enumerated() where (i + d) % 5 != 4 {
                var seg = ActivitySegment(start: day.addingTimeInterval(p.0 * 3600), end: day.addingTimeInterval(p.1 * 3600),
                                          app: p.2, bundleId: "seed.\(p.2)", category: p.3, verdict: p.4, lockIn: true)
                if seg.end < .now { try? store.db.write { try seg.insert($0) } }
            }
        }
        try? store.setSetting("statsSummary", "Two hours of CAD before lunch. That's the good stuff.")
    }
}
