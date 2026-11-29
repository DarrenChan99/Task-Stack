import Foundation

public struct NagSettings: Sendable, Equatable {
    /// Push strength multiplier on the ladder timings: 1 = Max (default), 3 = Gentle.
    public var push: Double
    /// 1 in normal builds; 1/60 with the debug `-fast` flag (minutes become seconds).
    public var timeScale: Double

    public init(push: Double = 1, timeScale: Double = 1) {
        self.push = min(Swift.max(push, 1), 3)
        self.timeScale = timeScale
    }

    var escalateAfter: TimeInterval { 15 * 60 * push * timeScale }
    var takeoverEvery: TimeInterval { 10 * 60 * push * timeScale }
    var snoozeFor: TimeInterval { 30 * 60 * timeScale }
    static let dotWindow: TimeInterval = 2 * 3600
}

public enum Delivery: Equatable, Sendable {
    case banner     // level 2
    case panel      // level 3: panel opens itself and pins
    case takeover   // level 4, repeats
    case decision   // replaces any of the above once snoozeCount > 2
}

public enum NagAction: Equatable, Sendable {
    case update(id: Int64, level: Int, nextNagAt: Date?)
    case deliver(id: Int64, Delivery)
}

/// The reminder ladder as a pure function. `nextNagAt` is the earliest moment the item may move again:
/// the next escalation step, or the end of a snooze.
public enum NagEngine {
    public static func evaluate(_ items: [Item], checkedHabits: Set<Int64>, now: Date, settings: NagSettings,
                                calendar: Calendar = .current) -> [NagAction] {
        var actions: [NagAction] = []
        for item in items {
            guard let id = item.id else { continue }
            func set(_ level: Int, _ next: Date?) {
                if level != item.nagLevel || next != item.nextNagAt { actions.append(.update(id: id, level: level, nextNagAt: next)) }
            }
            let active = item.deletedAt == nil && item.completedAt == nil && !(item.kind == .habit && checkedHabits.contains(id))
            guard active, let due = dueTime(item, now: now, calendar: calendar) else {
                set(0, nil)
                continue
            }
            if let next = item.nextNagAt, now < next { continue }   // snoozed, or waiting for the next step

            guard now >= due else {
                set(due.timeIntervalSince(now) <= NagSettings.dotWindow ? 1 : 0, nil)
                continue
            }
            let level = item.nagLevel < 2 ? 2 : min(item.nagLevel + 1, 4)
            set(level, now.addingTimeInterval(level == 4 ? settings.takeoverEvery : settings.escalateAfter))
            let delivery: Delivery = item.snoozeCount > 2 ? .decision : level == 2 ? .banner : level == 3 ? .panel : .takeover
            actions.append(.deliver(id: id, delivery))
        }
        return actions
    }

    /// Due time for tasks and reminders; today's slot for a habit scheduled today, else nil.
    /// nil = never nags: deadlines (you're there, or it's handed in) and the planner's prep blocks (suggestions).
    public static func dueTime(_ item: Item, now: Date, calendar: Calendar) -> Date? {
        if item.kind == .deadline || item.prepParentId != nil { return nil }
        guard item.kind == .habit else { return item.dueAt }
        let rule = item.rule ?? HabitRule(weekdays: Set(1...7))
        return rule.matches(now, calendar: calendar) ? rule.time(on: now, calendar: calendar) : nil
    }

    /// Drops one level for 30m and counts the snooze.
    public static func snooze(_ item: Item, now: Date, settings: NagSettings) -> Item {
        var i = item
        i.nagLevel = max(item.nagLevel - 1, 0)
        i.nextNagAt = now.addingTimeInterval(settings.snoozeFor)
        i.snoozeCount += 1
        return i
    }

    /// Clears the nag and moves the item to the top of Today. No timer.
    public static func doItNow(_ item: Item, now: Date, settings: NagSettings) -> Item {
        var i = item
        i.nagLevel = 0
        i.nextNagAt = now.addingTimeInterval(settings.snoozeFor)
        i.isFocus = item.kind == .task
        i.scheduledStart = now
        return i
    }

    public static func reschedule(_ item: Item, to date: Date) -> Item {
        var i = item
        i.dueAt = date
        i.nagLevel = 0
        i.nextNagAt = nil
        i.snoozeCount = 0
        return i
    }

    /// Menu bar icon follows the most urgent open item.
    public static func iconLevel(_ items: [Item]) -> Int {
        items.filter { $0.completedAt == nil && $0.deletedAt == nil }.map(\.nagLevel).max() ?? 0
    }
}
