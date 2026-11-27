import Foundation

/// "When you focused": one bar per day from the first to the last logged activity (clipped to 8a–midnight),
/// filled with a vertical gradient: green stops at each focus run's ends, red for drift, neutral time blends.
/// Port of `renderVals` in docs/design/StatsSettings.html.
public enum FocusGradient {
    public static let dayStart = 8.0, dayEnd = 24.0

    public struct Stop: Equatable, Sendable {
        public var at: Double          // 0...1 down the bar
        public var verdict: Verdict
        public init(at: Double, verdict: Verdict) { self.at = at; self.verdict = verdict }
    }

    public struct Bar: Equatable, Sendable {
        public var start: Double       // hours since midnight
        public var end: Double
        public var stops: [Stop]
    }

    public static func bar(_ segments: [ActivitySegment], day: Date, calendar: Calendar = .current) -> Bar? {
        let d0 = calendar.startOfDay(for: day)
        func hour(_ d: Date) -> Double { min(max(d.timeIntervalSince(d0) / 3600, dayStart), dayEnd) }
        let segs = segments.filter { hour($0.end) > hour($0.start) }.sorted { $0.start < $1.start }
        guard let a = segs.first.map({ hour($0.start) }), let b = segs.map({ hour($0.end) }).max(), b > a else { return nil }
        // Merge touching runs of the same verdict, then two stops per on/off run.
        var runs: [(s: Double, e: Double, v: Verdict)] = []
        for s in segs where s.verdict != .neutral {
            let (h0, h1) = (hour(s.start), hour(s.end))
            if let last = runs.last, last.v == s.verdict, h0 - last.e < 1.0 / 60 { runs[runs.count - 1].e = max(last.e, h1) }
            else { runs.append((h0, h1, s.verdict)) }
        }
        let stops = runs.flatMap { r in [Stop(at: (r.s - a) / (b - a), verdict: r.v), Stop(at: (r.e - a) / (b - a), verdict: r.v)] }
        return Bar(start: a, end: b, stops: stops)
    }
}
