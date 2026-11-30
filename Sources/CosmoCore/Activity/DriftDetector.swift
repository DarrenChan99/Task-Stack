import Foundation

/// Lock-in distraction thresholds (V1 spec): 10 min continuously off-task, or 20 off-task minutes within the last 30.
/// Switches of ≤ 20s don't break a streak. Only fires while the current activity is off-task.
public enum DriftDetector {
    public struct Drift: Equatable, Sendable {
        public var label: String          // "YouTube"
        public var minutes: Int           // off-task minutes shown on the card
        public var key: String            // what "This is work" whitelists
        public var title: String          // ...scoped to this window title on distracting sites
        public init(label: String, minutes: Int, key: String, title: String = "") {
            (self.label, self.minutes, self.key, self.title) = (label, minutes, key, title)
        }
    }

    public struct Rules: Sendable {
        public var grace: TimeInterval = 20
        public var continuous: TimeInterval = 10 * 60
        public var window: TimeInterval = 30 * 60
        public var total: TimeInterval = 20 * 60
        public init(scale: Double = 1) {
            continuous *= scale
            window *= scale
            total *= scale
        }
    }

    public static func evaluate(_ segments: [ActivitySegment], now: Date, lockedIn: Bool, rules: Rules = .init()) -> Drift? {
        guard lockedIn else { return nil }
        let segs = segments.filter { $0.start < now }.sorted { $0.start < $1.start }
        guard let current = segs.last, current.verdict == .off, now.timeIntervalSince(current.end) <= rules.grace else { return nil }

        let streak = offStreak(segs, now: now, grace: rules.grace)

        let from = now.addingTimeInterval(-rules.window)
        var byLabel: [String: TimeInterval] = [:]
        for s in segs where s.verdict == .off {
            let t = min(s.end, now).timeIntervalSince(max(s.start, from))
            if t > 0 { byLabel[s.label, default: 0] += t }
        }
        let total = byLabel.values.reduce(0, +)

        guard streak >= rules.continuous || total >= rules.total else { return nil }
        return Drift(label: current.label, minutes: Int(max(streak, total) / 60), key: current.key, title: current.title)
    }

    /// Continuous off-task seconds ending now (sorted segments up to now). Short non-off blips and short gaps are skipped, not counted.
    public static func offStreak(_ segs: [ActivitySegment], now: Date, grace: TimeInterval) -> TimeInterval {
        var streak: TimeInterval = 0
        var edge = now
        for s in segs.reversed() {
            let end = min(s.end, now)
            if edge.timeIntervalSince(end) > grace { break }            // idle gap
            if s.verdict == .off { streak += end.timeIntervalSince(s.start) } else if end.timeIntervalSince(s.start) > grace { break }
            edge = s.start
        }
        return streak
    }
}
