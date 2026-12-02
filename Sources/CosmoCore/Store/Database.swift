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
        m.registerMigration("v5-commitments") { db in
            try db.alter(table: "item") { t in
                t.add(column: "weight", .integer).notNull().defaults(to: 0)
                t.add(column: "context", .text)
                t.add(column: "estimateSource", .text).notNull().defaults(to: EstimateSource.default.rawValue)
            }
            try db.alter(table: "calendarVerdict") { t in t.add(column: "weight", .integer) }
            // Estimates someone chose (not the 15m default) are theirs: re-estimating leaves them alone.
            try db.execute(sql: "UPDATE item SET estimateSource = 'user' WHERE estimateMin != 15")
            // The old nightly's open prep steps were spam; the planner makes one block a day instead. Done ones stay for Stats.
            try db.execute(sql: "UPDATE item SET deletedAt = ? WHERE prepParentId IS NOT NULL AND completedAt IS NULL AND deletedAt IS NULL",
                           arguments: [Date()])
            // Calendar imports that are really deadlines (by verdict or by title: "APUSH Quiz") become .deadline, weight normal.
            let verdicts = Dictionary(uniqueKeysWithValues: try Row.fetchAll(db, sql: "SELECT key, verdict FROM calendarVerdict")
                .map { ($0["key"] as String, $0["verdict"] as String) })
            for row in try Row.fetchAll(db, sql: "SELECT id, title FROM item WHERE calendarEventId IS NOT NULL AND kind = 'task'") {
                let title: String = row["title"]
                guard verdicts[CalendarTriage.key(title)] == "deadline" || CalendarTriage.isDeadlineTitle(title) else { continue }
                try db.execute(sql: "UPDATE item SET kind = 'deadline', weight = 1 WHERE id = ?", arguments: [row["id"] as Int64])
            }
        }
        m.registerMigration("v6-retriage") { db in
            // Pre-weight model answers: re-ask once under the new rules so deadlines get a weight.
            try db.execute(sql: "DELETE FROM calendarVerdict WHERE source = 'model'")
        }
        m.registerMigration("v7-prepMin") { db in
            try db.alter(table: "item") { t in t.add(column: "prepMin", .integer) }
        }
        m.registerMigration("v8-estimateEdit") { db in
            // Every time the user changes an estimate: what Cosmo had (and where it came from), what they set.
            try db.create(table: "estimate_edit") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("itemId", .integer).notNull()
                t.column("kind", .text).notNull()
                t.column("category", .text).notNull()
                t.column("oldMin", .integer).notNull()
                t.column("newMin", .integer).notNull()
                t.column("oldSource", .text).notNull()
                t.column("at", .datetime).notNull()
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

    /// Prep blocks of one deadline, deleted ones included (a block deleted today means "skip today").
    public func prepBlocks(_ parentId: Int64) throws -> [Item] {
        try db.read { try Item.filter(Column("prepParentId") == parentId).order(Column("id")).fetchAll($0) }
    }

    public func item(_ id: Int64) throws -> Item? {
        try db.read { try Item.fetchOne($0, key: id) }
    }

    public func complete(_ id: Int64, at: Date) throws {
        try db.write {
            try $0.execute(sql: "UPDATE item SET completedAt = ?, nagLevel = 0, nextNagAt = NULL WHERE id = ?", arguments: [at, id])
        }
    }

    /// Done from a card or banner: a habit checks today's box (completing it would end the habit for good); anything else completes.
    public func done(_ id: Int64, at: Date) throws {
        guard let item = try item(id) else { return }
        guard item.kind == .habit else { return try complete(id, at: at) }
        if try !habitChecks(day: Self.dayKey(at)).contains(id) { try toggleHabit(id, day: Self.dayKey(at)) }
    }

    public func uncomplete(_ id: Int64) throws {
        try db.write { try $0.execute(sql: "UPDATE item SET completedAt = NULL WHERE id = ?", arguments: [id]) }
    }

    /// Planner hints: only the notes column, so a skip or Start made meanwhile isn't undone.
    public func setNotes(_ id: Int64, _ notes: String) throws {
        try db.write { _ = try Item.filter(key: id).updateAll($0, Column("notes").set(to: notes)) }
    }

    /// Re-estimate: only while the estimate is still the default, and only those two columns.
    public func setAIEstimate(_ id: Int64, _ minutes: Int) throws {
        try db.write {
            _ = try Item.filter(key: id).filter(Column("estimateSource") == EstimateSource.default.rawValue)
                .updateAll($0, Column("estimateMin").set(to: minutes), Column("estimateSource").set(to: EstimateSource.ai.rawValue))
        }
    }

    /// The item editor's Save. A new due date clears the nag (like reschedule); a changed estimate becomes the user's own.
    public func edit(_ item: Item, title: String, due: Date?, estimate: Int, key: Bool) throws {
        var i = item
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { i.title = t }
        if due != item.dueAt {
            i.dueAt = due
            i.nagLevel = 0
            i.nextNagAt = nil
            i.snoozeCount = 0
        }
        if estimate != item.estimateMin {
            i.estimateMin = estimate
            i.estimateSource = .user
        }
        if key != item.isKey { i.weight = key ? max(item.weight, Item.keyWeight) : min(item.weight, Item.keyWeight - 1) }
        guard i != item else { return }
        // Log the guess before EstimateLearner scaled it, or the factor would measure itself and drift back toward 1.
        // ponytail: divides by today's factor, not the one in force at guess time; close enough while it moves slowly.
        let guessed = item.estimateSource == .user ? item.estimateMin
            : max(1, Int((Double(item.estimateMin) / EstimateLearner.factor(self, category: item.kind.rawValue, source: item.estimateSource)).rounded()))
        try db.write { db in
            try i.update(db)
            if estimate != item.estimateMin, let id = item.id {
                try db.execute(sql: """
                    INSERT INTO estimate_edit(itemId, kind, category, oldMin, newMin, oldSource, at) VALUES (?, ?, ?, ?, ?, ?, ?)
                    """, arguments: [id, item.kind.rawValue, item.kind.rawValue, guessed, estimate, item.estimateSource.rawValue, Date.now])
            }
        }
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
