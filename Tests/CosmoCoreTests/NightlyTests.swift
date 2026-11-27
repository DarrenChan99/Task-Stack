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

    @Test func prepJSONBecomesDatedItemsBeforeTheDeadline() async throws {
        let (s, parent) = try store()
        let r = await Nightly.run(store: s, now: now, calendar: cal) { system, _, thinking, _ in
            if system.contains("prep sessions") {
                #expect(thinking)
                return #"<think>plan</think>{"items":[{"title":"Review chapters 1-3","whenPhrase":"tomorrow","estimateMin":45},{"title":"Practice test","whenPhrase":"in 9 days","estimateMin":60}]}"#
            }
            if system.contains("Estimate") { return #"{"results":[{"id":2,"estimateMin":5}]}"# }
            return #"{"summary":"Quiet day. Midterm prep starts tomorrow."}"#
        }
        #expect(r.prepCreated == 2 && r.reestimated == 1 && r.errors.isEmpty)
        let prep = try s.activeItems().filter { $0.prepParentId == parent }
        #expect(prep.map(\.title) == ["Review chapters 1-3", "Practice test"])
        #expect(prep.allSatisfy { $0.notes == "prep:\(parent)" })
        let due = try s.item(parent)!.dueAt!
        #expect(cal.isDate(prep[0].dueAt!, inSameDayAs: now.addingTimeInterval(86_400)))
        #expect(prep[1].dueAt! < due)                                   // clamped before the deadline
        #expect(try s.item(2)!.estimateMin == 5)
        #expect(try s.setting("statsSummary") == "Quiet day. Midterm prep starts tomorrow.")
        // Second run: already prepped, nothing new.
        let again = await Nightly.run(store: s, now: now, calendar: cal) { _, _, _, _ in #"{"items":[],"results":[],"summary":"x"}"# }
        #expect(again.prepCreated == 0)
    }

    @Test func badJSONTwiceWritesNothing() async throws {
        let (s, _) = try store()
        let before = try s.activeItems()
        let calls = Counter()
        let r = await Nightly.run(store: s, now: now, calendar: cal) { _, _, _, _ in calls.bump(); return "sorry, I can't" }
        #expect(calls.n == 6)                                           // 3 jobs × (try + one retry)
        #expect(r.errors.count == 3 && r.prepCreated == 0)
        #expect(try s.activeItems() == before)
        #expect(try s.setting("statsSummary") == nil)
    }
}

@Suite struct PrepDaysTests {
    @Test func onlyDaysBeforeTheDueDay() {
        let cal = Calendar(identifier: .gregorian)
        let thu = cal.date(from: DateComponents(year: 2026, month: 11, day: 26, hour: 4))!
        let mon = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23))!
        #expect(Nightly.prepDays(now: thu, due: mon, calendar: cal) == ["tomorrow", "saturday", "sunday"])
        // Due in 2 days: tomorrow only. Far deadline: capped at a week of day names.
        #expect(Nightly.prepDays(now: thu, due: cal.date(byAdding: .day, value: 2, to: thu)!, calendar: cal) == ["tomorrow"])
        #expect(Nightly.prepDays(now: thu, due: cal.date(byAdding: .day, value: 12, to: thu)!, calendar: cal).count == 6)
    }
}
