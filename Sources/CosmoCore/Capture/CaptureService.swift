import Foundation
import GRDB

/// Capture → items (+ calendar events) and one captureLog row each; undo within 10s removes them all.
public struct CaptureService: Sendable {
    public static let undoWindow: TimeInterval = 10
    let store: Store

    public init(store: Store) { self.store = store }

    @discardableResult
    public func capture(_ raw: String, now: Date = .now,
                        addEvent: (ParsedCapture) -> String? = { _ in nil }) throws -> (items: [Item], logId: Int64) {
        try capture(RuleParser.parseMany(raw, now: now), raw: raw, now: now, addEvent: addEvent)
    }

    /// `addEvent` saves an event to the calendar and returns its id; nil (no access) keeps it as a reminder item.
    /// Returns the stored items and the capture's log id (pass it to `undo`).
    @discardableResult
    public func capture(_ parsed: [ParsedCapture], raw: String, now: Date = .now,
                        addEvent: (ParsedCapture) -> String? = { _ in nil }) throws -> (items: [Item], logId: Int64) {
        let rows: [(ParsedCapture, String?)] = (parsed.isEmpty ? [RuleParser.parse(raw, now: now)] : parsed).map { p in
            guard p.kind == .event else { return (p, nil) }
            if let id = addEvent(p) { return (p, id) }
            var r = p
            r.kind = .reminder
            return (r, nil)
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .sortedKeys
        let jsons = try rows.map { String(decoding: try encoder.encode($0.0), as: UTF8.self) }
        let factor = EstimateLearner.factor(store, source: .default)
        return try store.db.write { db in
            var items: [Item] = []
            var first: Int64?
            for ((p, eventId), json) in zip(rows, jsons) {
                var itemId: Int64?
                if eventId == nil {
                    var item = p.item
                    item.createdAt = now
                    // A guessed estimate (not one the user said) follows their past corrections; it stays `.default`, so nightly still refines it.
                    if item.kind == .task, item.estimateSource == .default, item.estimateMin > 0 {
                        item.estimateMin = EstimateLearner.scaled(item.estimateMin, factor: factor)
                    }
                    try item.insert(db)
                    items.append(item)
                    itemId = item.id
                }
                var log = CaptureLog(rawText: raw, parsedJSON: json, itemId: itemId, at: now)
                log.eventId = eventId
                log.captureId = first
                try log.insert(db)
                first = first ?? log.id
            }
            return (items, first!)
        }
    }

    /// Returns false when the window has passed or the capture was already undone.
    @discardableResult
    public func undo(logId: Int64, now: Date = .now, removeEvent: (String) -> Void = { _ in }) throws -> Bool {
        let eventIds: [String]? = try store.db.write { db in
            let logs = try CaptureLog.filter(Column("id") == logId || Column("captureId") == logId).fetchAll(db)
            guard let head = logs.first(where: { $0.id == logId }), head.undoneAt == nil,
                  now.timeIntervalSince(head.at) <= Self.undoWindow else { return nil }
            for id in logs.compactMap(\.itemId) { _ = try Item.deleteOne(db, key: id) }
            try db.execute(sql: "UPDATE captureLog SET undoneAt = ? WHERE id = ? OR captureId = ?", arguments: [now, logId, logId])
            return logs.compactMap(\.eventId)
        }
        guard let eventIds else { return false }
        eventIds.forEach(removeEvent)
        return true
    }
}
