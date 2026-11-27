import Foundation
import GRDB

/// SQLite via GRDB at ~/Library/Application Support/Cosmo/cosmo.sqlite.
public final class Store: Sendable {
    public let db: DatabaseQueue

    /// `path == nil` gives an in-memory database (tests).
    public init(path: String?) throws {
        db = try path.map { try DatabaseQueue(path: $0) } ?? DatabaseQueue()
        try Self.migrator.migrate(db)
    }

    public static func appDefault() throws -> Store {
        let dir = URL.applicationSupportDirectory.appending(path: "Cosmo")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try Store(path: dir.appending(path: "cosmo.sqlite").path)
    }

    static var migrator: DatabaseMigrator {
        var m = DatabaseMigrator()
        m.registerMigration("v1") { db in
            try db.create(table: "item") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("kind", .text).notNull()
                t.column("title", .text).notNull()
                t.column("notes", .text).notNull().defaults(to: "")
                t.column("isFocus", .boolean).notNull().defaults(to: false)
                t.column("estimateMin", .integer).notNull().defaults(to: 15)
                t.column("dueAt", .datetime)
                t.column("scheduledStart", .datetime)
                t.column("habitRule", .text)
                t.column("createdAt", .datetime).notNull()
                t.column("completedAt", .datetime)
                t.column("deletedAt", .datetime)
                t.column("snoozeCount", .integer).notNull().defaults(to: 0)
                t.column("nagLevel", .integer).notNull().defaults(to: 0)
                t.column("nextNagAt", .datetime)
                t.column("prepParentId", .integer).references("item", onDelete: .setNull)
            }
            try db.create(table: "habitCheck") { t in
                t.column("itemId", .integer).notNull().references("item", onDelete: .cascade)
                t.column("day", .text).notNull()
                t.primaryKey(["itemId", "day"])
            }
            try db.create(table: "setting") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
            try db.create(table: "captureLog") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("rawText", .text).notNull()
                t.column("parsedJSON", .text).notNull()
                t.column("itemId", .integer).references("item", onDelete: .setNull)
                t.column("at", .datetime).notNull()
                t.column("undoneAt", .datetime)
            }
        }
        m.registerMigration("v2-multiCapture") { db in
            try db.alter(table: "captureLog") { t in
                t.add(column: "captureId", .integer)
                t.add(column: "eventId", .text)
            }
        }
        m.registerMigration("v3-activity") { db in
            try db.create(table: "activitySegment") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("start", .datetime).notNull().indexed()
                t.column("end", .datetime).notNull()
                t.column("app", .text).notNull()
                t.column("bundleId", .text).notNull()
                t.column("title", .text).notNull()
                t.column("url", .text)
                t.column("key", .text).notNull().indexed()       // classification key: domain, else bundle id
                t.column("category", .text).notNull()
                t.column("verdict", .text).notNull()
                t.column("lockIn", .boolean).notNull().defaults(to: false)
            }
            try db.create(table: "classification") { t in
                t.primaryKey("key", .text)
                t.column("verdict", .text).notNull()
                t.column("category", .text).notNull()
                t.column("source", .text).notNull()
                t.column("updatedAt", .datetime).notNull()
            }
            try db.create(table: "lockInSchedule") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("weekdays", .text).notNull()                   // HabitRule digits, 1 = Sunday
                t.column("startMin", .integer).notNull()
                t.column("endMin", .integer).notNull()
            }
            // V1 default: weekdays 5:30–9:30p.
            try db.execute(sql: "INSERT INTO lockInSchedule(weekdays, startMin, endMin) VALUES ('23456', 1050, 1290)")
        }
        m.registerMigration("v4-calendar") { db in
            try db.alter(table: "item") { t in t.add(column: "calendarEventId", .text) }
            try db.create(index: "item_on_calendarEventId", on: "item", columns: ["calendarEventId"])
            try db.create(table: "calendarVerdict") { t in
                t.primaryKey("key", .text)
                t.column("verdict", .text).notNull()                    // deadline | task | event | ask
                t.column("source", .text).notNull()                     // user | model
                t.column("confidence", .double).notNull()
                t.column("updatedAt", .datetime).notNull()
            }
        }
        return m
    }

    // MARK: items

    public func insert(_ item: inout Item) throws {
        item = try db.write { [item] db in
            var copy = item
            try copy.insert(db)
            return copy
        }
    }

    public func save(_ item: Item) throws {
        try db.write { try item.update($0) }
    }

    public func activeItems() throws -> [Item] {
        try db.read { try Item.filter(Column("deletedAt") == nil).order(Column("id")).fetchAll($0) }
    }

    public func item(_ id: Int64) throws -> Item? {
        try db.read { try Item.fetchOne($0, key: id) }
    }

    public func complete(_ id: Int64, at: Date) throws {
        try db.write {
            try $0.execute(sql: "UPDATE item SET completedAt = ?, nagLevel = 0, nextNagAt = NULL WHERE id = ?", arguments: [at, id])
        }
    }

    public func uncomplete(_ id: Int64) throws {
        try db.write { try $0.execute(sql: "UPDATE item SET completedAt = NULL WHERE id = ?", arguments: [id]) }
    }

    public func softDelete(_ ids: [Int64], at: Date) throws {
        try db.write { db in
            _ = try Item.filter(keys: ids).updateAll(db, Column("deletedAt").set(to: at), Column("nagLevel").set(to: 0),
                                                Column("nextNagAt").set(to: nil))
        }
    }

    public func restore(_ ids: [Int64]) throws {
        try db.write { _ = try Item.filter(keys: ids).updateAll($0, Column("deletedAt").set(to: nil)) }
    }

    // MARK: habits

    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public func habitChecks(day: String) throws -> Set<Int64> {
        try db.read { Set(try Int64.fetchAll($0, sql: "SELECT itemId FROM habitCheck WHERE day = ?", arguments: [day])) }
    }

    /// Last `days` days ending today, oldest first, for the 7-square streak.
    public func habitHistory(_ id: Int64, days: [String]) throws -> [Bool] {
        let done = try db.read {
            Set(try String.fetchAll($0, sql: "SELECT day FROM habitCheck WHERE itemId = ?", arguments: [id]))
        }
        return days.map(done.contains)
    }

    public func toggleHabit(_ id: Int64, day: String) throws {
        try db.write { db in
            if try Bool.fetchOne(db, sql: "SELECT 1 FROM habitCheck WHERE itemId = ? AND day = ?", arguments: [id, day]) != nil {
                try db.execute(sql: "DELETE FROM habitCheck WHERE itemId = ? AND day = ?", arguments: [id, day])
            } else {
                try db.execute(sql: "INSERT INTO habitCheck(itemId, day) VALUES (?, ?)", arguments: [id, day])
                try db.execute(sql: "UPDATE item SET nagLevel = 0, nextNagAt = NULL WHERE id = ?", arguments: [id])
            }
        }
    }

    // MARK: settings

    public func setting(_ key: String) throws -> String? {
        try db.read { try String.fetchOne($0, sql: "SELECT value FROM setting WHERE key = ?", arguments: [key]) }
    }

    public func setSetting(_ key: String, _ value: String) throws {
        try db.write {
            try $0.execute(sql: "INSERT INTO setting(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value",
                           arguments: [key, value])
        }
    }
}
