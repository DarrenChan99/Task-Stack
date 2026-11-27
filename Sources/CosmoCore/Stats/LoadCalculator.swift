import Foundation

public enum LoadBand: Sendable { case light, medium, heavy }

public struct DayLoad: Equatable, Sendable, Identifiable {
    public var day: Date        // start of day
    public var minutes: Int
    public var items: [Item]
    public var band: LoadBand { LoadCalculator.band(minutes) }
    public var id: Date { day }
}

/// Planned minutes per day: estimates of items due that day plus habits scheduled on it.
/// Today also carries undated and overdue open work, since that's what the Today list shows.
/// Timed calendar events (meetings) add their minutes to the day they start on; all-day ones don't.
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
            let isToday = day == today
            let due = live.filter { item in
                if item.kind == .habit { return item.rule?.matches(day, calendar: calendar) ?? true }
                if let d = item.dueAt, calendar.isDate(d, inSameDayAs: day) { return true }
                guard isToday else { return false }
                if let done = item.completedAt { return done >= today && (item.dueAt ?? .distantPast) < today }
                return (item.dueAt ?? .distantPast) < today
            }
            let meetings = events.filter { !$0.isAllDay && calendar.isDate($0.start, inSameDayAs: day) }
                .map { max(0, Int($0.end.timeIntervalSince($0.start) / 60)) }.reduce(0, +)
            return DayLoad(day: day, minutes: due.map(\.estimateMin).reduce(0, +) + meetings, items: due)
        }
    }
}
