import Foundation

/// Adaptive reminders as a pure ladder over the activity segments (DriftDetector pattern).
/// Track A (not locked in, on an `.off` app): icon hint, then bubbles with shrinking gaps, then a sticky card.
/// Track B (locked in, drifting): bubble 1m, sticky 3m, takeover 10m (the takeover itself is DriftDetector's).
public enum Nudge {
    /// The off-task card's second line: the nearest open dated item still ahead ("SUNY application due in 3 days.").
    public static func nearestDeadline(_ items: [Item], now: Date, calendar: Calendar = .current) -> String? {
        guard let next = items.filter({ $0.completedAt == nil && $0.deletedAt == nil && $0.kind != .habit && $0.prepParentId == nil
            && ($0.dueAt ?? .distantPast) >= now }).min(by: { $0.dueAt! < $1.dueAt! }), let due = next.dueAt else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        return "\(next.title) due \(days == 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days")."
    }

    public enum Stage: Equatable, Sendable { case hint, bubble(Int), sticky, takeover }

    public struct Result: Equatable, Sendable {
        public var stage: Stage
        public var label: String
        public var bundleId: String
        public var streak: TimeInterval
        public var key = ""               // for "This is work", same as DriftDetector.Drift
        public var title = ""
    }

    public struct Context: Sendable {
        public var push = 1.0                // 1 = Max ... 3 = Gentle
        public var scale = 1.0               // 1/60 under -fast
        public var bedtimeHour = 23
        public var workLeft = true
        public var keyRunway = false
        public var runwayDays: Int?          // nearest key deadline
        public var inWindow = false          // inside a schedule or the best focus window
        public var freeDay = false
        public init() {}

        /// <1 = faster. Gentle push, a free day or a late evening slow it down; a close runway or a focus window speeds it up.
        func factor(hour: Int) -> Double {
            var f = push
            if inWindow || (runwayDays ?? 99) <= 3 { f *= 0.8 }
            if freeDay || hour >= bedtimeHour - 2 { f *= 1.25 }
            return f
        }
    }

    /// Per-launch memory; the caller resets `fired` when the streak ends.
    public struct State: Equatable, Sendable {
        public var fired: Stage?
        public var breakUntil: Date?
        public var breakNotified = true
        public var snoozeUntil: Date?
        var snoozeDay = 0
        var snoozesUsed = 0
        public init() {}

        /// "5 more min": 5, then 3, then gone for the day. nil = no snooze left.
        public static func snoozeMinutes(used: Int) -> Int? { used == 0 ? 5 : used == 1 ? 3 : nil }

        public func snoozeLeft(now: Date, calendar: Calendar = .current) -> Int? {
            Self.snoozeMinutes(used: calendar.ordinality(of: .day, in: .era, for: now) == snoozeDay ? snoozesUsed : 0)
        }

        @discardableResult
        public mutating func snooze(now: Date, scale: Double = 1, calendar: Calendar = .current) -> Int? {
            guard let m = snoozeLeft(now: now, calendar: calendar) else { return nil }
            let day = calendar.ordinality(of: .day, in: .era, for: now) ?? 0
            snoozesUsed = (day == snoozeDay ? snoozesUsed : 0) + 1
            snoozeDay = day
            snoozeUntil = now.addingTimeInterval(Double(m) * 60 * scale)
            return m
        }

        public mutating func startBreak(minutes: Int, now: Date, scale: Double = 1) {
            breakUntil = now.addingTimeInterval(Double(minutes) * 60 * scale)
            breakNotified = false
        }

        /// True once, when a break has just run out.
        public mutating func breakJustEnded(now: Date) -> Bool {
            guard let b = breakUntil, now >= b, !breakNotified else { return false }
            breakNotified = true
            return true
        }
    }

    /// Gap after the Nth bubble, minutes: ×0.7 each step, floor 2.
    static let gaps: [Double] = [10, 7, 5, 3, 2]

    /// Minutes into the off-task streak at which each step fires (before adaptive scaling).
    static func trackA(_ f: Double) -> (hint: Double, bubbles: [Double], sticky: Double) {
        var t = 15.0
        var bubbles = [t]
        for g in gaps.prefix(2) { t += g; bubbles.append(t) }       // 15, 25, 32
        let sticky = t + gaps[2]                                     // after 3 ignored bubbles…
        return (10 * f, bubbles.map { $0 * f }, min(sticky * f, 45))  // …or ~45m, even when slowed
    }

    public static func evaluate(_ segments: [ActivitySegment], now: Date, lockedIn: Bool, ctx: Context = .init(),
                                state: State = .init(), calendar: Calendar = .current) -> Result? {
        guard ctx.workLeft || ctx.keyRunway else { return nil }
        let hour = calendar.component(.hour, from: now)
        if hour >= ctx.bedtimeHour || hour < 6 { return nil }
        if let b = state.breakUntil, now < b { return nil }
        if let s = state.snoozeUntil, now < s { return nil }

        let segs = segments.filter { $0.start < now }.sorted { $0.start < $1.start }
        let grace = 20.0
        guard let cur = segs.last, cur.verdict == .off, now.timeIntervalSince(cur.end) <= grace else { return nil }
        let streak = DriftDetector.offStreak(segs, now: now, grace: grace)
        let m = streak / 60 / ctx.scale
        func result(_ s: Stage) -> Result { Result(stage: s, label: cur.label, bundleId: cur.bundleId, streak: streak, key: cur.key, title: cur.title) }

        if lockedIn { return m >= 10 ? result(.takeover) : m >= 3 ? result(.sticky) : m >= 1 ? result(.bubble(1)) : nil }

        let a = trackA(ctx.factor(hour: hour))
        if m >= a.sticky { return result(.sticky) }
        if let n = a.bubbles.lastIndex(where: { m >= $0 }) { return result(.bubble(n + 1)) }
        return m >= a.hint ? result(.hint) : nil
    }
}
