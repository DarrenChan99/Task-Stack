import Foundation
import Testing
@testable import CosmoCore

@Suite struct PlannerTests {
    let cal = Calendar.current
    var now: Date { cal.date(bySettingHour: 7, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))! }
    func inDays(_ d: Int, _ h: Int = 9) -> Date { cal.date(byAdding: .day, value: d, to: cal.date(bySettingHour: h, minute: 0, second: 0, of: now)!)! }
    func deadline(_ title: String, weight: Int, days: Int, id: Int64? = nil) -> Item {
        var i = Item(kind: .deadline, title: title, estimateMin: 0, dueAt: inDays(days), weight: weight)
        i.id = id
        return i
    }

    @Test func lengthsByWeightAndFinalThreeDays() {
        #expect(Planner.blockMin(weight: 3, daysLeft: 10) == 90)
        #expect(Planner.blockMin(weight: 3, daysLeft: 3) == 120)
        #expect(Planner.blockMin(weight: 2, daysLeft: 10) == 45)
        #expect(Planner.blockMin(weight: 2, daysLeft: 2) == 60)
        #expect(Planner.blockMin(weight: 1, daysLeft: 1) == 30)
    }

    @Test func atMostThreeByWeightOverDaysLeftWithinHorizon() {
        let items = [
            deadline("SAT", weight: 3, days: 6, id: 1),           // 0.5
            deadline("Driving test", weight: 2, days: 2, id: 2),  // 1.0
            deadline("Quiz", weight: 1, days: 3, id: 3),          // 0.33
            deadline("Essay", weight: 1, days: 4, id: 4),         // 0.25
            deadline("Far quiz", weight: 1, days: 5, id: 5),      // outside normal's 4-day horizon
            deadline("Far test", weight: 2, days: 20, id: 6),     // outside big's 14
            deadline("Routine", weight: 0, days: 1, id: 7),
            deadline("Today", weight: 3, days: 0, id: 8),         // nothing left to prep
        ]
        let picks = Planner.pick(items, now: now, calendar: cal)
        #expect(picks.map(\.parent.title) == ["Driving test", "SAT", "Quiz"])
        #expect(picks.map(\.minutes) == [60, 90, 30])
        #expect(picks.map(\.daysLeft) == [2, 6, 3])
    }

    @Test func overrideAndStop() {
        var sat = deadline("SAT", weight: 3, days: 6, id: 1); sat.prepMin = 120
        var test = deadline("Test", weight: 2, days: 2, id: 2); test.prepMin = 0
        #expect(Planner.pick([sat, test], now: now, calendar: cal).map(\.minutes) == [120])
    }

    @Test func scalesDownToFitFreeTime() {
        let picks = Planner.pick([deadline("SAT", weight: 3, days: 6, id: 1), deadline("Test", weight: 2, days: 2, id: 2),
                                  deadline("Quiz", weight: 1, days: 3, id: 3)], now: now, calendar: cal)
        let fit = Planner.fit(picks, freeMin: 100)
        #expect(fit.map(\.minutes).reduce(0, +) <= 100)
        #expect(fit.allSatisfy { $0.minutes >= 15 && $0.minutes % 5 == 0 })
        #expect(Planner.fit(picks, freeMin: 600).map(\.minutes) == picks.map(\.minutes))
    }

    @Test func plansTodayOnlyWithHintsAndReplacesLeftovers() async throws {
        let s = try Store(path: nil)
        var sat = Item(kind: .deadline, title: "SAT", estimateMin: 0, dueAt: inDays(6), weight: 3)
        sat.context = "weak at math"
        try s.insert(&sat)
        let prompts = Box()
        let gen: Nightly.Generate = { system, prompt, _, _ in
            prompts.add(prompt)
            #expect(system.contains("hints"))
            return #"{"hints":["Timed math section 3","Review missed algebra","x"]}"#
        }
        var r = await Planner.plan(store: s, now: now, calendar: cal, freeMin: nil, generate: gen)
        #expect(r.created == 1 && r.errors.isEmpty)
        var blocks = try s.activeItems().filter { $0.prepParentId == sat.id }
        #expect(blocks.map(\.title) == ["SAT prep · 6 days"])
        #expect(blocks[0].estimateMin == 90 && blocks[0].kind == .task && blocks[0].estimateSource == .ai)
        #expect(blocks[0].notes == "Timed math section 3\nReview missed algebra\nx")
        #expect(cal.isDate(blocks[0].dueAt!, inSameDayAs: now))
        #expect(prompts.all[0].contains("weak at math") && prompts.all[0].contains("6 days"))

        // Same day again: nothing new. Deleted today = skip today, not recreated.
        r = await Planner.plan(store: s, now: now.addingTimeInterval(3600), calendar: cal, freeMin: nil, generate: gen)
        #expect(r.created == 0)
        try s.softDelete([blocks[0].id!], at: now)
        r = await Planner.plan(store: s, now: now.addingTimeInterval(7200), calendar: cal, freeMin: nil, generate: gen)
        #expect(r.created == 0)

        // Next day: yesterday's (restored, unfinished) block is replaced, not stacked; earlier hints reach the prompt.
        try s.restore([blocks[0].id!])
        r = await Planner.plan(store: s, now: inDays(1, 7), calendar: cal, freeMin: nil, generate: gen)
        blocks = try s.activeItems().filter { $0.prepParentId == sat.id }
        #expect(r.created == 1 && blocks.map(\.title) == ["SAT prep · 5 days"])
        #expect(prompts.all.last!.contains("Timed math section 3"))
    }

    @Test func hintSaveDoesNotUndoASkipMadeWhileTheModelThinks() async throws {
        let s = try Store(path: nil)
        var sat = Item(kind: .deadline, title: "SAT", estimateMin: 0, dueAt: inDays(6), weight: 3)
        try s.insert(&sat)
        let gen: Nightly.Generate = { _, _, _, _ in
            let ids = try s.activeItems().filter { $0.prepParentId != nil }.compactMap(\.id)
            try s.softDelete(ids, at: .now)                                      // user hits "skip today" meanwhile
            return #"{"hints":["a","b"]}"#
        }
        _ = await Planner.plan(store: s, now: now, calendar: cal, freeMin: nil, generate: gen)
        #expect(try s.activeItems().filter { $0.prepParentId != nil }.isEmpty)
    }

    @Test func leftoverBlocksGoEvenWhenTheParentIsNotPickedToday() async throws {
        let s = try Store(path: nil)
        var sat = Item(kind: .deadline, title: "SAT", estimateMin: 0, dueAt: inDays(0, 8), weight: 3)   // today: no block
        try s.insert(&sat)
        var old = Item(kind: .task, title: "SAT prep · tomorrow", estimateMin: 120, dueAt: inDays(-1, 23))
        old.prepParentId = sat.id
        try s.insert(&old)
        _ = await Planner.plan(store: s, now: now, calendar: cal, freeMin: nil) { _, _, _, _ in #"{"hints":["a"]}"# }
        #expect(try s.activeItems().filter { $0.prepParentId != nil }.isEmpty)
    }

    @Test func badHintsStillMakeTheBlock() async throws {
        let s = try Store(path: nil)
        var quiz = Item(kind: .deadline, title: "Physics quiz", estimateMin: 0, dueAt: inDays(2), weight: 1)
        try s.insert(&quiz)
        let r = await Planner.plan(store: s, now: now, calendar: cal, freeMin: nil) { _, _, _, _ in "nope" }
        #expect(r.created == 1 && r.errors.count == 1)
        #expect(try s.activeItems().filter { $0.prepParentId == quiz.id }.map(\.notes) == [""])
    }
}

final class Box: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []
    func add(_ s: String) { lock.withLock { items.append(s) } }
    var all: [String] { lock.withLock { items } }
}
