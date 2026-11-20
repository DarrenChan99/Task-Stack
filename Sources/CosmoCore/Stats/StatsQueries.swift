import Foundation

/// Completion stats over items + habit checks (day key → checked habit ids). Pure.
public enum StatsQueries {
    public struct DayCount: Equatable, Sendable, Identifiable {
        public var day: Date
        public var count: Int
        public var id: Date { day }
    }
    public struct Week: Equatable, Sendable { public var plannedMin, doneMin, doneCount, plannedCount: Int }
    public struct Streak: Equatable, Sendable { public var item: Item; public var days: Int }

    /// Items completed plus habits checked, per day, for the last `days` days ending today, oldest first.
    public static func completedPerDay(_ items: [Item], checks: [String: Set<Int64>], days: Int = 14, now: Date,
                                       calendar: Calendar = .current) -> [DayCount] {
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().map { back in
            let day = calendar.date(byAdding: .day, value: -back, to: today)!
            let done = items.filter { $0.deletedAt == nil && $0.completedAt.map { calendar.isDate($0, inSameDayAs: day) } == true }.count
            return DayCount(day: day, count: done + (checks[Store.dayKey(day, calendar: calendar)]?.count ?? 0))
        }
    }

    /// This calendar week: planned load (LoadCalculator) vs. estimates of what got done.
    public static func week(_ items: [Item], checks: [String: Set<Int64>], now: Date, calendar: Calendar = .current) -> Week {
        let interval = calendar.dateInterval(of: .weekOfYear, for: now)!
        let loads = LoadCalculator.week(items, from: interval.start, now: now, calendar: calendar)
        let live = items.filter { $0.deletedAt == nil }
        let done = live.filter { $0.kind != .habit && $0.completedAt.map(interval.contains) == true }
        let habits = Dictionary(uniqueKeysWithValues: live.filter { $0.kind == .habit }.compactMap { h in h.id.map { ($0, h) } })
        let checked = loads.flatMap { checks[Store.dayKey($0.day, calendar: calendar)] ?? [] }.compactMap { habits[$0] }
        return Week(plannedMin: loads.map(\.minutes).reduce(0, +),
                    doneMin: (done + checked).map(\.estimateMin).reduce(0, +),
                    doneCount: done.count + checked.count,
                    plannedCount: loads.map(\.items.count).reduce(0, +))
    }

    /// Consecutive scheduled days checked, counting back from today (or yesterday if today isn't checked yet).
    public static func streaks(_ items: [Item], checks: [String: Set<Int64>], now: Date, calendar: Calendar = .current) -> [Streak] {
        items.filter { $0.kind == .habit && $0.deletedAt == nil }.compactMap { h -> Streak? in
            guard let id = h.id else { return nil }
            func checked(_ d: Date) -> Bool { checks[Store.dayKey(d, calendar: calendar)]?.contains(id) == true }
            func scheduled(_ d: Date) -> Bool { h.rule?.matches(d, calendar: calendar) ?? true }
            var day = calendar.startOfDay(for: now)
            if !checked(day) { day = calendar.date(byAdding: .day, value: -1, to: day)! }
            var n = 0
            for _ in 0..<366 {   // ponytail: capped at a year back
                if scheduled(day) { if checked(day) { n += 1 } else { break } }
                day = calendar.date(byAdding: .day, value: -1, to: day)!
            }
            return Streak(item: h, days: n)
        }
        .sorted { $0.days > $1.days }
    }

    public static func snoozes(_ items: [Item]) -> (total: Int, most: Item?) {
        let live = items.filter { $0.deletedAt == nil }
        let most = live.max { $0.snoozeCount < $1.snoozeCount }
        return (live.map(\.snoozeCount).reduce(0, +), (most?.snoozeCount ?? 0) > 0 ? most : nil)
    }
}
