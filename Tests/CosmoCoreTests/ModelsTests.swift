import Foundation
import Testing
@testable import CosmoCore

@Suite struct ModelsTests {
    let store = try! Store(path: nil)
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func insertAssignsIdAndRoundTrips() throws {
        var item = Item(kind: .task, title: "Order BG80 string reel", estimateMin: 10, createdAt: now)
        try store.insert(&item)
        #expect(item.id != nil)
        let all = try store.activeItems()
        #expect(all == [item])
    }

    @Test func completeAndUncomplete() throws {
        var item = Item(kind: .task, title: "a", createdAt: now)
        try store.insert(&item)
        try store.complete(item.id!, at: now)
        #expect(try store.activeItems().first?.completedAt == now)
        try store.uncomplete(item.id!)
        #expect(try store.activeItems().first?.completedAt == nil)
    }

    @Test func softDeleteHidesAndRestoreBringsBack() throws {
        var a = Item(kind: .task, title: "a", createdAt: now)
        var b = Item(kind: .reminder, title: "b", createdAt: now)
        try store.insert(&a)
        try store.insert(&b)
        try store.softDelete([a.id!, b.id!], at: now)
        #expect(try store.activeItems().isEmpty)
        try store.restore([a.id!])
        #expect(try store.activeItems().map(\.title) == ["a"])
    }

    @Test func habitChecksToggle() throws {
        var h = Item(kind: .habit, title: "Footwork drills", habitRule: "1234567", createdAt: now)
        try store.insert(&h)
        try store.toggleHabit(h.id!, day: "2027-01-15")
        #expect(try store.habitChecks(day: "2027-01-15") == [h.id!])
        try store.toggleHabit(h.id!, day: "2027-01-15")
        #expect(try store.habitChecks(day: "2027-01-15").isEmpty)
    }

    @Test func settingsPersist() throws {
        try store.setSetting("push", "2.0")
        #expect(try store.setting("push") == "2.0")
        #expect(try store.setting("missing") == nil)
    }
}
