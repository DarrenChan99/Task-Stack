import Foundation

public enum LoadBand: Sendable { case light, medium, heavy }

public struct DayLoad: Equatable, Sendable, Identifiable {
    public var day: Date        // start of day
    /// Work: task and prep estimates plus habits. Deadlines add 0 (their prep blocks carry the work).
    public var minutes: Int
    /// Timed one-off events clipped to this day: less free time, but not work.
    public var busyMin: Int = 0
    public var items: [Item]
    /// Every event touching this day, multi-day ones on each day they cover.
    public var events: [CalendarEvent] = []
    public var band: LoadBand { LoadCalculator.band(minutes) }
    public var id: Date { day }
    /// Key deadlines on this day.
    public var keyItems: [Item] { items.filter { $0.kind == .deadline && $0.isKey } }
    /// Heavy days only: the two biggest pieces of work ("Essay 2h · SAT prep · 6 days 90m").
    public var why: String? {
        guard band == .heavy else { return nil }
        return items.filter { $0.kind != .deadline }.sorted { $0.estimateMin > $1.estimateMin }.prefix(2)
            .map { "\($0.title) \($0.estimateMin >= 120 && $0.estimateMin % 60 == 0 ? "\($0.estimateMin / 60)h" : "\($0.estimateMin)m")" }
            .joined(separator: " · ")
    }
}

/// Planned work per day: estimates of items due that day plus habits scheduled on it. Done items still count, so Stats
/// stays honest. Today also carries undated and overdue open work, since that's what the Today list shows.
/// Events never count as work: timed one-offs are `busyMin`, routine (recurring/repeated) and all-day ones nothing.
public enum LoadCalculator {
    public static let mediumMin = 90       // 1.5h
    public static let heavyMin = 210       // 3.5h
    public static let fullScaleMin = 360   // bar is full at 6h

    public static func band(_ minutes: Int) -> LoadBand {
        minutes > heavyMin ? .heavy : minutes >= mediumMin ? .medium : .light
    }

    public static func week(_ items: [Item], events: [CalendarEvent] = [], from start: Date, days: Int = 7, now: Date,
                            calendar: Calendar = .current) -> [DayLoad] {
        let today = calendar.startOfDay(for: now)
        let live = items.filter { $0.deletedAt == nil }
        return (0..<days).map { offset in
            let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: start))!
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let isToday = day == today
            let due = live.filter { item in
                if item.kind == .habit { return item.rule?.matches(day, calendar: calendar) ?? true }
                if let d = item.dueAt, calendar.isDate(d, inSameDayAs: day) { return true }
                guard isToday, item.kind != .deadline else { return false }
                if let done = item.completedAt { return done >= today && (item.dueAt ?? .distantPast) < today }
                return (item.dueAt ?? .distantPast) < today
            }
            let touching = events.filter { $0.start < next && ($0.end > day || ($0.end <= $0.start && $0.start >= day)) }
            let busy = touching.filter { !$0.isAllDay && !$0.isRoutine }
                .map { max(0, Int(min($0.end, next).timeIntervalSince(max($0.start, day)) / 60)) }.reduce(0, +)
            return DayLoad(day: day, minutes: due.filter { $0.kind != .deadline }.map(\.estimateMin).reduce(0, +),
                           busyMin: busy, items: due, events: touching)
        }
    }
}
