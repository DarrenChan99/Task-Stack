import Foundation
import GRDB

public enum ItemKind: String, Codable, Sendable, CaseIterable, DatabaseValueConvertible {
    /// `.event` only appears on a parsed capture: CaptureService saves it to the calendar (or as a reminder), never as an item.
    /// `.deadline` is a dated thing you attend or hand in (test, quiz, due date): it adds no work load, its prep blocks do.
    case task, habit, reminder, event, deadline
}

/// Where an item's estimate came from. Only `.default` estimates get re-estimated.
public enum EstimateSource: String, Codable, Sendable, DatabaseValueConvertible { case user, ai, `default` }

/// V1 `item` table. Columns for later features (prepParentId, scheduledStart) are kept so no migration rewrite is needed.
public struct Item: Codable, Sendable, Hashable, Identifiable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var kind: ItemKind
    public var title: String
    public var notes: String
    public var isFocus: Bool
    public var estimateMin: Int
    public var dueAt: Date?
    public var scheduledStart: Date?
    public var habitRule: String?
    public var createdAt: Date
    public var completedAt: Date?
    public var deletedAt: Date?
    public var snoozeCount: Int
    public var nagLevel: Int
    public var nextNagAt: Date?
    public var prepParentId: Int64?
    /// The calendar event this task was imported from (CalendarTriage), so a moved event moves the task.
    public var calendarEventId: String?
    /// 0 none, 1 normal, 2 big, 3 huge. Key = weight ≥ 2.
    public var weight: Int
    /// The user's own words about it ("weak at math"), for the planner's hints.
    public var context: String?
    public var estimateSource: EstimateSource
    /// A deadline's daily prep: nil = planner decides, 0 = stopped, > 0 = the user's minutes per day ("SAT: 2h/day").
    public var prepMin: Int?

    public init(kind: ItemKind, title: String, notes: String = "", isFocus: Bool = false, estimateMin: Int = 15,
                dueAt: Date? = nil, habitRule: String? = nil, createdAt: Date = .now, weight: Int = 0,
                estimateSource: EstimateSource = .default) {
        self.weight = weight
        self.estimateSource = estimateSource
        self.kind = kind
        self.title = title
        self.notes = notes
        self.isFocus = isFocus
        self.estimateMin = estimateMin
        self.dueAt = dueAt
        self.habitRule = habitRule
        self.createdAt = createdAt
        snoozeCount = 0
        nagLevel = 0
    }

    public static let databaseTableName = "item"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct CaptureLog: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var rawText: String
    public var parsedJSON: String
    public var itemId: Int64?
    public var at: Date
    public var undoneAt: Date?
    /// Rows from one multi-item capture point at the first row's id (nil on the first row itself).
    public var captureId: Int64?
    /// Calendar event created instead of an item.
    public var eventId: String?

    public init(rawText: String, parsedJSON: String, itemId: Int64?, at: Date) {
        self.rawText = rawText
        self.parsedJSON = parsedJSON
        self.itemId = itemId
        self.at = at
    }

    public static let databaseTableName = "captureLog"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

/// "1234567@19:00": Calendar weekdays (1 = Sunday … 7 = Saturday), optional time of day.
public struct HabitRule: Equatable, Sendable {
    public var weekdays: Set<Int>
    public var minute: Int?
    public static let defaultMinute = 18 * 60

    public init(weekdays: Set<Int>, minute: Int? = nil) {
        self.weekdays = weekdays
        self.minute = minute
    }

    public init?(string: String) {
        let parts = string.split(separator: "@", maxSplits: 1)
        guard let days = parts.first, !days.isEmpty else { return nil }
        let set = Set(days.compactMap { $0.wholeNumberValue })
        guard set.count == days.count, set.allSatisfy((1...7).contains) else { return nil }
        weekdays = set
        if parts.count == 2 {
            let hm = parts[1].split(separator: ":").compactMap { Int($0) }
            guard hm.count == 2 else { return nil }
            minute = hm[0] * 60 + hm[1]
        }
    }

    public var string: String {
        let days = weekdays.sorted().map(String.init).joined()
        guard let minute else { return days }
        return days + String(format: "@%02d:%02d", minute / 60, minute % 60)
    }

    public func matches(_ date: Date, calendar: Calendar) -> Bool {
        weekdays.contains(calendar.component(.weekday, from: date))
    }

    /// The habit's due time on the given day.
    public func time(on day: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: day).addingTimeInterval(TimeInterval((minute ?? Self.defaultMinute) * 60))
    }
}

extension Item {
    public static let keyWeight = 2
    public var isKey: Bool { weight >= Self.keyWeight }
    public var rule: HabitRule? { habitRule.flatMap(HabitRule.init(string:)) }
}
