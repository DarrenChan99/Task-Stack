import Foundation
import GRDB
import Testing
@testable import CosmoCore

@Suite struct CaptureUndoTests {
    let store = try! Store(path: nil)
    let now = Date.now

    @Test func captureInsertsItemAndLog() throws {
        let (items, logId) = try CaptureService(store: store).capture("buy milk", now: now)
        #expect(items.map(\.title) == ["Buy milk"])
        #expect(try store.activeItems().map(\.id) == items.map(\.id))
        let log = try store.db.read { try CaptureLog.fetchOne($0, key: logId) }
        #expect(log?.itemId == items[0].id)
        #expect(log?.rawText == "buy milk")
        #expect(log?.parsedJSON.contains("\"title\":\"Buy milk\"") == true)
    }

    @Test func undoWithinTenSecondsDeletesItemAndMarksLog() throws {
        let service = CaptureService(store: store)
        let (_, logId) = try service.capture("buy milk", now: now)
        #expect(try service.undo(logId: logId, now: now.addingTimeInterval(9)))
        #expect(try store.activeItems().isEmpty)
        let log = try store.db.read { try CaptureLog.fetchOne($0, key: logId) }
        #expect(log?.undoneAt != nil)
    }

    @Test func undoAfterTenSecondsIsRefused() throws {
        let service = CaptureService(store: store)
        let (_, logId) = try service.capture("buy milk", now: now)
        #expect(try !service.undo(logId: logId, now: now.addingTimeInterval(11)))
        #expect(try store.activeItems().count == 1)
    }

    @Test func multiItemCaptureUndoesAsOne() throws {
        let service = CaptureService(store: store)
        let raw = "dentist friday 3pm and finish essay by thursday, also gym every day at 7"
        var added: [String] = [], removed: [String] = []
        let (items, logId) = try service.capture(raw, now: now, addEvent: { added.append($0.title); return "ev1" })
        #expect(added == ["Dentist"])
        #expect(items.map(\.kind) == [.task, .habit])          // the event went to the calendar, not the store
        #expect(try store.activeItems().count == 2)
        #expect(try service.undo(logId: logId, now: now, removeEvent: { removed.append($0) }))
        #expect(try store.activeItems().isEmpty)
        #expect(removed == ["ev1"])
        #expect(try store.db.read { try CaptureLog.filter(Column("undoneAt") == nil).fetchCount($0) } == 0)
    }

    @Test func eventWithoutCalendarBecomesReminder() throws {
        let (items, _) = try CaptureService(store: store).capture("team meeting tomorrow 10am", now: now)
        #expect(items.map(\.kind) == [.reminder])
        #expect(items[0].dueAt != nil)
    }
}
