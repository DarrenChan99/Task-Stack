import Foundation
import GRDB

/// Capture → item + captureLog row; undo within 10s removes the item and marks the log undone.
public struct CaptureService: Sendable {
    public static let undoWindow: TimeInterval = 10
    let store: Store

    public init(store: Store) { self.store = store }

    @discardableResult
    public func capture(_ raw: String, now: Date = .now) throws -> (item: Item, logId: Int64) {
        let parsed = RuleParser.parse(raw, now: now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(parsed), as: UTF8.self)
        return try store.db.write { db in
            var item = parsed.item
            item.createdAt = now
            try item.insert(db)
            var log = CaptureLog(rawText: raw, parsedJSON: json, itemId: item.id, at: now)
            try log.insert(db)
            return (item, log.id!)
        }
    }

    /// Returns false when the window has passed or the capture was already undone.
    @discardableResult
    public func undo(logId: Int64, now: Date = .now) throws -> Bool {
        try store.db.write { db in
            guard let log = try CaptureLog.fetchOne(db, key: logId), log.undoneAt == nil,
                  now.timeIntervalSince(log.at) <= Self.undoWindow else { return false }
            if let id = log.itemId { _ = try Item.deleteOne(db, key: id) }
            try db.execute(sql: "UPDATE captureLog SET undoneAt = ? WHERE id = ?", arguments: [now, logId])
            return true
        }
    }
}
