import Foundation

public struct TodayGroups: Equatable, Sendable {
    public var focus: [Item] = []
    public var tasks: [Item] = []
    public var habits: [Item] = []
    public var comingUp: [Item] = []
    /// Key deadlines (weight ≥ 2) from today through `keyDays`, soonest first.
    public var keyComing: [Item] = []
    /// Today's prep blocks (Planner), open or done today.
    public var prep: [Item] = []

    public init(focus: [Item] = [], tasks: [Item] = [], habits: [Item] = [], comingUp: [Item] = []) {
        self.focus = focus
        self.tasks = tasks
        self.habits = habits
        self.comingUp = comingUp
    }

    /// Minutes of undone work on today's list ("3h 10m of work left").
    public func workLeftMin(checkedHabits: Set<Int64>) -> Int {
        (prep + focus + tasks).filter { $0.completedAt == nil && $0.kind != .deadline }.map(\.estimateMin).reduce(0, +)
            + habits.filter { !checkedHabits.contains($0.id ?? -1) }.map(\.estimateMin).reduce(0, +)
    }
}

public enum TodayGrouping {
    public static let comingUpDays = 7
    public static let keyDays = 14

    public static func group(_ items: [Item], now: Date, calendar: Calendar = .current) -> TodayGroups {
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let horizon = calendar.date(byAdding: .day, value: comingUpDays + 1, to: today)!
        let keyHorizon = calendar.date(byAdding: .day, value: keyDays + 1, to: today)!
        var g = TodayGroups()

        for item in items where item.deletedAt == nil {
            if item.kind == .habit {
                if item.rule?.matches(now, calendar: calendar) ?? true { g.habits.append(item) }
                continue
            }
            if item.kind == .deadline && item.isKey && item.completedAt == nil, let due = item.dueAt, due >= today {
                if due < keyHorizon { g.keyComing.append(item) }
                continue
            }
            if let done = item.completedAt {
                guard done >= today else { continue }
            } else if let due = item.dueAt, due >= tomorrow {
                if due < horizon { g.comingUp.append(item) }
                continue
            }
            if item.prepParentId != nil { g.prep.append(item) }
            else if item.isFocus && item.kind == .task { g.focus.append(item) } else { g.tasks.append(item) }
        }
        g.focus.sort(by: order)
        g.tasks.sort(by: order)
        g.habits.sort { ($0.rule?.minute ?? HabitRule.defaultMinute, $0.id ?? 0) < ($1.rule?.minute ?? HabitRule.defaultMinute, $1.id ?? 0) }
        g.comingUp.sort { $0.dueAt! < $1.dueAt! }
        g.keyComing.sort { $0.dueAt! < $1.dueAt! }
        g.prep.sort(by: order)
        return g
    }

    /// "TODAY", "tomorrow", "in 6 days", "passed".
    public static func countdown(_ due: Date, now: Date, calendar: Calendar = .current) -> String {
        switch Planner.daysLeft(due, now: now, calendar: calendar) {
        case ..<0: "passed"
        case 0: "TODAY"
        case 1: "tomorrow"
        case let n: "in \(n) days"
        }
    }

    /// Undone first; "Do it now" (scheduledStart) bumps to the top, newest first; then by due time, undated last.
    static func order(_ a: Item, _ b: Item) -> Bool {
        if (a.completedAt == nil) != (b.completedAt == nil) { return a.completedAt == nil }
        if a.scheduledStart != b.scheduledStart {
            return (a.scheduledStart ?? .distantPast) > (b.scheduledStart ?? .distantPast)
        }
        if a.dueAt != b.dueAt { return (a.dueAt ?? .distantFuture) < (b.dueAt ?? .distantFuture) }
        return (a.id ?? 0) < (b.id ?? 0)
    }
}
