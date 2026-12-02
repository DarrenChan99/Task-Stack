import Foundation
import Testing
@testable import CosmoCore

@Suite struct ItemEditTests {
    @Test func editMovesDueResetsNagAndMarksEstimateAsTheUsers() throws {
        let s = try Store(path: nil)
        var i = Item(kind: .task, title: "Essay", estimateMin: 30, dueAt: .now.addingTimeInterval(-600), estimateSource: .ai)
        i.nagLevel = 4; i.snoozeCount = 3; i.nextNagAt = .now
        try s.insert(&i)
        let due = Date.now.addingTimeInterval(86_400)
        try s.edit(i, title: "History essay", due: due, estimate: 60, key: false)
        let e = try s.item(i.id!)!
        #expect(e.title == "History essay" && abs(e.dueAt!.timeIntervalSince(due)) < 0.01)
        #expect(e.nagLevel == 0 && e.snoozeCount == 0 && e.nextNagAt == nil)
        #expect(e.estimateMin == 60 && e.estimateSource == .user)
    }

    @Test func untouchedEstimateKeepsItsSourceAndKeyTogglesWeight() throws {
        let s = try Store(path: nil)
        var d = Item(kind: .deadline, title: "SAT", estimateMin: 0, dueAt: .now.addingTimeInterval(86_400), weight: 1)
        try s.insert(&d)
        try s.edit(d, title: "SAT", due: d.dueAt, estimate: 0, key: true)
        #expect(try s.item(d.id!)!.weight == 2 && s.item(d.id!)!.estimateSource == .default)
        try s.edit(try s.item(d.id!)!, title: "SAT", due: d.dueAt, estimate: 0, key: false)
        #expect(try s.item(d.id!)!.weight == 1)
    }

    @Test func doneOnAHabitChecksTodayInsteadOfEndingIt() throws {
        let s = try Store(path: nil)
        var h = Item(kind: .habit, title: "Footwork", habitRule: "1234567@09:00")
        h.nagLevel = 3
        try s.insert(&h)
        try s.done(h.id!, at: .now)
        try s.done(h.id!, at: .now)   // a second Done the same day doesn't uncheck it
        #expect(try s.item(h.id!)!.completedAt == nil && s.item(h.id!)!.nagLevel == 0)
        #expect(try s.habitChecks(day: Store.dayKey(.now)).contains(h.id!))
    }
}
