import Foundation
import Testing
@testable import CosmoCore

@Suite struct NightlyTests {
    let cal = Calendar.current
    var tuesday4am: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 4))! }
    /// Real clock: RuleParser's NSDataDetector resolves "tomorrow" against the system date, not `now`.
    let now = Date.now

    func store(dueInDays: Double = 5) throws -> (Store, Int64) {
        let s = try Store(path: nil)
        var essay = Item(kind: .task, title: "Physics midterm", estimateMin: 120, dueAt: now.addingTimeInterval(dueInDays * 86_400), createdAt: now)
        try s.insert(&essay)
        var quick = Item(kind: .task, title: "Buy milk", estimateMin: 15, createdAt: now)
        try s.insert(&quick)
        return (s, essay.id!)
    }

    @Test func dueAfter3amOncePerDay() {
        #expect(Nightly.isDue(lastRunDay: nil, now: tuesday4am, calendar: cal))
        #expect(!Nightly.isDue(lastRunDay: Store.dayKey(tuesday4am, calendar: cal), now: tuesday4am, calendar: cal))
        #expect(!Nightly.isDue(lastRunDay: nil, now: tuesday4am.addingTimeInterval(-2 * 3600), calendar: cal))
    }

    @Test func plansPrepReestimatesDefaultsOnlyAndSummarizes() async throws {
        let (s, _) = try store()
        var sat = Item(kind: .deadline, title: "SAT", estimateMin: 0, dueAt: now.addingTimeInterval(6 * 86_400), createdAt: now, weight: 3)
        try s.insert(&sat)
        var typed = Item(kind: .task, title: "Typed 15", estimateMin: 15, createdAt: now, estimateSource: .user)
        try s.insert(&typed)
        let r = await Nightly.run(store: s, now: now, calendar: cal) { system, prompt, _, _ in
            if system.contains("hints") { return #"{"hints":["Timed math section"]}"# }
            if system.contains("Estimate") {
                #expect(!prompt.contains("Typed 15") && prompt.contains("Buy milk"))
                return #"{"results":[{"id":2,"estimateMin":5}]}"#
            }
            return #"{"summary":"Quiet day. SAT prep starts today."}"#
        }
        #expect(r.prepCreated == 1 && r.reestimated == 1 && r.errors.isEmpty)
        let milk = try s.item(2)!
        #expect(milk.estimateMin == 5 && milk.estimateSource == .ai)
        #expect(try s.activeItems().filter { $0.prepParentId == sat.id }.count == 1)
        #expect(try s.setting("statsSummary") == "Quiet day. SAT prep starts today.")
    }

    @Test func reestimatesFollowTheUsersPastCorrections() async throws {
        let s = try Store(path: nil)
        for n in 0..<3 {
            var i = Item(kind: .task, title: "Lab report \(n)", estimateMin: 30, createdAt: now, estimateSource: .ai)
            try s.insert(&i)
            try s.edit(i, title: i.title, due: nil, estimate: 60, key: false)
        }
        var milk = Item(kind: .task, title: "Buy milk", estimateMin: 15, createdAt: now)
        try s.insert(&milk)
        let milkId = milk.id!
        _ = await Nightly.run(store: s, now: now, calendar: cal) { system, _, _, _ in
            if system.contains("Estimate") {
                #expect(system.contains("Lab report 0") && system.contains("the user said 60m"))
                return #"{"results":[{"id":\#(milkId),"estimateMin":10}]}"#
            }
            return #"{"summary":"ok"}"#
        }
        #expect(try s.item(milkId)!.estimateMin == 20)
    }

    @Test func badJSONTwiceWritesNothing() async throws {
        let (s, _) = try store()
        let before = try s.activeItems()
        let calls = Counter()
        let r = await Nightly.run(store: s, now: now, calendar: cal) { _, _, _, _ in calls.bump(); return "sorry, I can't" }
        #expect(calls.n == 4)                                           // 2 jobs × (try + one retry); no deadline to prep
        #expect(r.errors.count == 2 && r.prepCreated == 0)
        #expect(try s.activeItems() == before)
        #expect(try s.setting("statsSummary") == nil)
    }
}
