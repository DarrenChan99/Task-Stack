import Foundation

/// A key deadline's lane on the calendar: from where its prep starts to its due day, in one of 4 stable colour slots.
public struct Runway: Equatable, Sendable, Identifiable {
    public var item: Item
    public var colorSlot: Int       // 0…3
    public var start: Date          // start of day
    public var due: Date            // start of day
    public var id: Int64 { item.id ?? 0 }

    /// Dim far from the due date, full on it: 0.35 → 1 along the runway.
    public func opacity(on day: Date) -> Double {
        let span = due.timeIntervalSince(start)
        guard span > 0 else { return 1 }
        return 0.35 + 0.65 * min(max(day.timeIntervalSince(start) / span, 0), 1)
    }

    public func covers(_ day: Date) -> Bool { day >= start && day <= due }
}

public enum Runways {
    public static let lanes = 4
    /// Huge deadlines get 21 days of runway, big ones 7 (the board), unless prep blocks started earlier.
    public static func length(_ weight: Int) -> Int { weight >= 3 ? 21 : 7 }

    public struct Result: Equatable, Sendable {
        public var runways: [Runway]    // due today or later, slots 0–3
        public var extra: [Runway]      // no lane left: shown as "+N"
        public var overflow: Int { extra.count }
    }

    /// Greedy interval colouring over every open key deadline (overdue ones keep their lane history, so lanes don't jump
    /// as runways end); only those due today or later are returned.
    public static func build(_ items: [Item], now: Date, calendar: Calendar = .current) -> Result {
        let today = calendar.startOfDay(for: now)
        func day(_ d: Date, _ n: Int = 0) -> Date { calendar.date(byAdding: .day, value: n, to: calendar.startOfDay(for: d))! }
        let prep = Dictionary(grouping: items.filter { $0.deletedAt == nil }, by: \.prepParentId)
        let all: [(Item, Date, Date)] = items.compactMap { i in
            guard i.kind == .deadline, i.isKey, i.completedAt == nil, i.deletedAt == nil, let due = i.dueAt else { return nil }
            let d = day(due)
            let earliestPrep = prep[i.id]?.compactMap(\.dueAt).map { day($0) }.min()
            return (i, min(day(d, -length(i.weight)), earliestPrep ?? .distantFuture), d)
        }.sorted { ($0.1, $0.2, $0.0.id ?? 0) < ($1.1, $1.2, $1.0.id ?? 0) }
        var laneEnds: [Date] = []
        var out = Result(runways: [], extra: [])
        for (i, s, d) in all {
            let lane = laneEnds.firstIndex { $0 < s } ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(d) } else { laneEnds[lane] = d }
            guard d >= today else { continue }
            if lane < lanes { out.runways.append(Runway(item: i, colorSlot: lane, start: s, due: d)) }
            else { out.extra.append(Runway(item: i, colorSlot: lanes - 1, start: s, due: d)) }
        }
        return out
    }
}
