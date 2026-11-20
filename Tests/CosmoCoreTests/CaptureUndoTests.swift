import Foundation
import Testing
@testable import CosmoCore

@Suite struct CaptureUndoTests {
    let store = try! Store(path: nil)
    let now = Date.now

    @Test func captureInsertsItemAndLog() throws {
        let (item, logId) = try CaptureService(store: store).capture("buy milk", now: now)
        #expect(item.title == "Buy milk")
        #expect(try store.activeItems().map(\.id) == [item.id])
        let log = try store.db.read { try CaptureLog.fetchOne($0, key: logId) }
        #expect(log?.itemId == item.id)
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
}
