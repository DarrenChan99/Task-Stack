import Foundation
import GRDB

public enum Verdict: String, Codable, Sendable, CaseIterable, DatabaseValueConvertible { case on, off, neutral }

/// One stretch of the same front app + window title + address. Extended in place while the sample doesn't change.
public struct ActivitySegment: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var start: Date
    public var end: Date
    public var app: String
    public var bundleId: String
    public var title: String
    public var url: String?
    public var key: String
    public var category: String
    public var verdict: Verdict
    public var lockIn: Bool

    public init(start: Date, end: Date, app: String, bundleId: String, title: String = "", url: String? = nil,
                category: String = "Other", verdict: Verdict = .neutral, lockIn: Bool = false) {
        self.start = start
        self.end = end
        self.app = app
        self.bundleId = bundleId
        self.title = title
        self.url = url
        key = Classifier.key(bundleId: bundleId, url: url)
        self.category = category
        self.verdict = verdict
        self.lockIn = lockIn
    }

    public var seconds: TimeInterval { end.timeIntervalSince(start) }
    /// "YouTube" for a site, else the app name.
    public var label: String { url != nil ? (category == "Other" ? key : category) : app }
    public static let databaseTableName = "activitySegment"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }
}

public struct Classification: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    /// list = the Distracting chips in Settings; user = "This is work"; model = the classifier agent.
    public enum Source: String, Codable, Sendable, DatabaseValueConvertible { case list, user, model }
    public var key: String
    public var verdict: Verdict
    public var category: String
    public var source: Source
    public var updatedAt: Date

    public init(key: String, verdict: Verdict, category: String, source: Source, updatedAt: Date = .now) {
        self.key = key
        self.verdict = verdict
        self.category = category
        self.source = source
        self.updatedAt = updatedAt
    }

    public static let databaseTableName = "classification"
}

public struct LockInSchedule: Codable, Sendable, Equatable, FetchableRecord, MutablePersistableRecord {
    public var id: Int64?
    public var weekdays: String
    public var startMin: Int
    public var endMin: Int

    public init(weekdays: String, startMin: Int, endMin: Int) {
        self.weekdays = weekdays
        self.startMin = startMin
        self.endMin = endMin
    }

    public static let databaseTableName = "lockInSchedule"
    public mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    /// The window containing `now`, if any (same-day windows only; ponytail: no past-midnight schedules).
    public func window(containing now: Date, calendar: Calendar = .current) -> DateInterval? {
        guard let rule = HabitRule(string: weekdays), rule.matches(now, calendar: calendar) else { return nil }
        let day = calendar.startOfDay(for: now)
        let s = day.addingTimeInterval(Double(startMin) * 60), e = day.addingTimeInterval(Double(endMin) * 60)
        return s <= now && now < e ? DateInterval(start: s, end: e) : nil
    }
}

/// Lock in = manual on, or inside a schedule window the user hasn't switched off. Cosmo never switches it off itself.
public enum LockIn {
    public static func isOn(manual: Bool, offUntil: Date?, schedules: [LockInSchedule], now: Date, calendar: Calendar = .current) -> Bool {
        if manual { return true }
        guard schedules.contains(where: { $0.window(containing: now, calendar: calendar) != nil }) else { return false }
        return offUntil.map { now >= $0 } ?? true
    }

    /// End of the schedule window now, so toggling off mid-window keeps it off until the window ends.
    public static func windowEnd(schedules: [LockInSchedule], now: Date, calendar: Calendar = .current) -> Date? {
        schedules.compactMap { $0.window(containing: now, calendar: calendar)?.end }.max()
    }
}

extension Store {
    // MARK: activity

    /// Extend the last segment if the sample matches it and it ended within `gap` seconds, else start a new one.
    /// Merged segments stop growing at this length, so a range query can bound `start` and use its index.
    public static let maxSegment: TimeInterval = 3600

    @discardableResult
    public func logActivity(_ sample: ActivitySegment, gap: TimeInterval = 30) throws -> ActivitySegment {
        try db.write { db in
            if var last = try ActivitySegment.order(Column("id").desc).fetchOne(db),
               last.bundleId == sample.bundleId, last.title == sample.title, last.url == sample.url,
               sample.start.timeIntervalSince(last.end) <= gap, sample.end.timeIntervalSince(last.start) <= Self.maxSegment {
                last.end = sample.end
                last.verdict = sample.verdict
                last.category = sample.category
                last.lockIn = last.lockIn || sample.lockIn
                try last.update(db)
                return last
            }
            var s = sample
            try s.insert(db)
            return s
        }
    }

    public func segments(from: Date, to: Date) throws -> [ActivitySegment] {
        try db.read {
            try ActivitySegment.filter(Column("start") >= from.addingTimeInterval(-Self.maxSegment) && Column("start") < to && Column("end") > from)
                .order(Column("start")).fetchAll($0)
        }
    }

    /// Retention: Stats look back a month; nightly drops anything older than 90 days.
    public func pruneActivity(before date: Date) throws {
        _ = try db.write { try ActivitySegment.filter(Column("end") < date).deleteAll($0) }
    }

    /// A late classifier answer relabels the recent segments for that key, so drift and Stats see it.
    public func relabelSegments(key: String, title: String? = nil, verdict: Verdict, category: String, since: Date) throws {
        try db.write {
            try $0.execute(sql: "UPDATE activitySegment SET verdict = ?, category = ? WHERE key = ? AND end >= ? AND (? IS NULL OR title = ?)",
                           arguments: [verdict, category, key, since, title, title])
        }
    }

    // MARK: classification

    public func classifications() throws -> [String: Classification] {
        try db.read { Dictionary(uniqueKeysWithValues: try Classification.fetchAll($0).map { ($0.key, $0) }) }
    }

    public func setClassification(_ c: Classification) throws { try db.write { try c.save($0) } }
    public func deleteClassification(_ key: String) throws { _ = try db.write { try Classification.deleteOne($0, key: key) } }

    // MARK: lock in

    public func lockInSchedules() throws -> [LockInSchedule] { try db.read { try LockInSchedule.order(Column("id")).fetchAll($0) } }

    public func replaceLockInSchedules(_ schedules: [LockInSchedule]) throws {
        try db.write { db in
            _ = try LockInSchedule.deleteAll(db)
            for var s in schedules { s.id = nil; try s.insert(db) }
        }
    }
}
