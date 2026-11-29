import Foundation

/// A calendar event as Cosmo shows it: read-only, filled from EventKit by the app.
public struct CalendarEvent: Equatable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var colorHex: UInt32
    /// Triage features (CalendarTriage.rule).
    public var attendees: Int
    public var calendarTitle: String
    /// "local" | "caldav" | "exchange" | "subscription" | "birthday"
    public var calendarType: String
    /// Has a URL or a video-call link.
    public var hasURL: Bool
    /// Part of a repeating series (EKEvent.hasRecurrenceRules).
    public var recurring = false
    /// How many events with this title (CalendarTriage.key) are in the fetch window, when they're ≥ 5 days apart (else 1).
    public var occurrences = 1
    /// School, practice, lunch: routine, so it adds no load and isn't a Key thing.
    public var isRoutine: Bool { recurring || occurrences >= 2 }

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool = false, colorHex: UInt32 = 0xFFFFFF,
                attendees: Int = 0, calendarTitle: String = "", calendarType: String = "local", hasURL: Bool = false) {
        self.attendees = attendees
        self.calendarTitle = calendarTitle
        self.calendarType = calendarType
        self.hasURL = hasURL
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
