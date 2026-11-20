import Foundation

/// A calendar event as Cosmo shows it: read-only, filled from EventKit by the app.
public struct CalendarEvent: Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var colorHex: UInt32

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, colorHex: UInt32 = 0xFFFFFF) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.colorHex = colorHex
    }
}

/// One line of "Coming up": a Cosmo item or a calendar event.
public enum UpcomingRow: Identifiable, Equatable, Sendable {
    case item(Item)
    case event(CalendarEvent)

    public var id: String {
        switch self {
        case .item(let i): "i\(i.id ?? 0)"
        case .event(let e): "e\(e.id)\(e.start.timeIntervalSince1970)"
        }
    }

    public var date: Date {
        switch self {
        case .item(let i): i.dueAt ?? .distantFuture
        case .event(let e): e.start
        }
    }

    public var title: String {
        switch self {
        case .item(let i): i.title
        case .event(let e): e.title
        }
    }
}

public enum Upcoming {
    /// Today's events that haven't ended plus events through the Coming-up horizon, merged with dated items by time.
    public static func merge(comingUp: [Item], events: [CalendarEvent], now: Date, calendar: Calendar = .current) -> [UpcomingRow] {
        let horizon = calendar.date(byAdding: .day, value: TodayGrouping.comingUpDays + 1, to: calendar.startOfDay(for: now))!
        let evs = events.filter { $0.end > now && $0.start < horizon }.map(UpcomingRow.event)
        return (comingUp.map(UpcomingRow.item) + evs).sorted { $0.date < $1.date }
    }
}
