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

    // MARK: activity (Lock in / tracking)

    public struct Activity: Equatable, Sendable {
        public var focusedMin = 0, driftedMin = 0, longestFocusMin = 0
        public var byCategory: [(category: String, minutes: Int)] = []
        public static func == (l: Self, r: Self) -> Bool {
            (l.focusedMin, l.driftedMin, l.longestFocusMin) == (r.focusedMin, r.driftedMin, r.longestFocusMin)
                && l.byCategory.map(\.category) == r.byCategory.map(\.category) && l.byCategory.map(\.minutes) == r.byCategory.map(\.minutes)
        }
    }

    /// Focused = on-task time, Drifted = off-task time, longest focus run (blips ≤ 20s and gaps ≤ 60s don't break it),
    /// and time per category, most first.
    public static func activity(_ segments: [ActivitySegment], blip: TimeInterval = 20, gap: TimeInterval = 60) -> Activity {
        let segs = segments.sorted { $0.start < $1.start }
        func total(_ v: Verdict) -> Double { segs.filter { $0.verdict == v }.map(\.seconds).reduce(0, +) }
        let best = runs(segs, blip: blip, gap: gap).all.map(\.duration).max() ?? 0
        let cats = Dictionary(grouping: segs, by: \.category).mapValues { $0.map(\.seconds).reduce(0, +) }
            .sorted { $0.value > $1.value }.map { (category: $0.key, minutes: Int(($0.value / 60).rounded())) }
        return Activity(focusedMin: Int((total(.on) / 60).rounded()), driftedMin: Int((total(.off) / 60).rounded()),
                        longestFocusMin: Int((best / 60).rounded()), byCategory: cats)
    }

    /// Focus runs over start-sorted segments: blips ≤ `blip` and gaps ≤ `gap` don't break a run; an off/neutral
    /// segment longer than `blip` does. `open` = the last run wasn't broken by a later segment.
    static func runs(_ segs: [ActivitySegment], blip: TimeInterval, gap: TimeInterval) -> (all: [DateInterval], open: Bool) {
        var all: [DateInterval] = [], open = false
        for s in segs {
            if let last = all.last, open, s.start.timeIntervalSince(last.end) > gap { open = false }
            if s.verdict == .on {
                if open { all[all.count - 1].end = max(all[all.count - 1].end, s.end) } else { all.append(DateInterval(start: s.start, end: s.end)) }
                open = true
            } else if s.seconds > blip {
                open = false
            }
        }
        return (all, open)
    }

    /// The focus run still going at `now` (same rules as `activity`), else 0. Feeds the Lock in meter.
    public static func currentRun(_ segments: [ActivitySegment], now: Date, blip: TimeInterval = 20, gap: TimeInterval = 60) -> TimeInterval {
        let r = runs(segments.sorted { $0.start < $1.start }, blip: blip, gap: gap)
        guard r.open, let last = r.all.last, now.timeIntervalSince(last.end) <= gap else { return 0 }
        return last.duration
    }

    /// Consecutive days with on-task minutes ≥ `goalMin`, back from today (or yesterday while today isn't there yet).
    public static func focusStreak(_ segments: [ActivitySegment], goalMin: Int, now: Date,
                                   calendar: Calendar = .current) -> (days: Int, todayMin: Int) {
        var perDay: [Date: Double] = [:]
        for s in segments where s.verdict == .on { perDay[calendar.startOfDay(for: s.start), default: 0] += s.seconds }
        func minutes(_ d: Date) -> Int { Int(((perDay[d] ?? 0) / 60).rounded()) }
        let today = calendar.startOfDay(for: now)
        var day = minutes(today) >= goalMin ? today : calendar.date(byAdding: .day, value: -1, to: today)!
        var n = 0
        while n < 60, minutes(day) >= goalMin {   // ponytail: capped at 60 days back (what the caller loads)
            n += 1
            day = calendar.date(byAdding: .day, value: -1, to: day)!
        }
        return (n, minutes(today))
    }

    /// Start hour of the 2-hour window (ending by midnight) with the most on-task time over the last `days` days;
    /// nil under an hour of focus in total. Feeds "You focus best 7–9pm; lock in then?".
    public static func bestFocusWindow(_ segments: [ActivitySegment], now: Date, days: Int = 14,
                                       calendar: Calendar = .current) -> Int? {
        let from = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))!
        var perHour = [Double](repeating: 0, count: 24)
        for s in segments where s.verdict == .on && s.end > from && s.start < now {
            var t = max(s.start, from)
            let end = min(s.end, now)
            while t < end {
                let next = calendar.dateInterval(of: .hour, for: t)!.end
                perHour[calendar.component(.hour, from: t)] += min(next, end).timeIntervalSince(t)
                t = next
            }
        }
        let windows: [Double] = (0...22).map { perHour[$0] + perHour[$0 + 1] }
        let best = windows.indices.max { windows[$0] < windows[$1] }!
        return windows[best] >= 3600 ? best : nil
    }

    /// 19 → "7–9pm", 11 → "11am–1pm", 22 → "10pm–12am".
    public static func hourRange(_ start: Int) -> String {
        func h(_ x: Int) -> Int { x % 12 == 0 ? 12 : x % 12 }
        func ap(_ x: Int) -> String { x % 24 < 12 ? "am" : "pm" }
        let end = start + 2
        let first = ap(start) == ap(end) ? "\(h(start))" : "\(h(start))" + ap(start)
        return first + "–\(h(end))" + ap(end)
    }
}

/// Lock in meter: an unbroken focus run fills the icon; each full `fullMin` is a level and the fill starts over.
public enum Meter {
    public static func levelFill(run: TimeInterval, fullMin: Double = 50) -> (level: Int, fill: Double) {
        let x = max(run, 0) / (fullMin * 60)
        return (Int(x), x - x.rounded(.down))
    }
}
