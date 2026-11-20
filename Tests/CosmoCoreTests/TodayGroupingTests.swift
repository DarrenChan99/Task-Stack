import Foundation
import Testing
@testable import CosmoCore

@Suite struct TodayGroupingTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }
    // Fri 2026-11-20 13:00 PT
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 13))! }
    func at(_ day: Int, _ hour: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }

    func item(_ id: Int64, _ kind: ItemKind, focus: Bool = false, due: Date? = nil, done: Date? = nil, rule: String? = nil) -> Item {
        var i = Item(kind: kind, title: "#\(id)", isFocus: focus, dueAt: due, habitRule: rule, createdAt: at(19, 9))
        i.id = id
        i.completedAt = done
        return i
    }

    @Test func splitsIntoSections() {
        let items = [
            item(1, .task, focus: true, due: at(20, 21)),
            item(2, .task),                                  // no due date → today
            item(3, .reminder, due: at(20, 17)),
            item(4, .task, due: at(18, 9)),                  // overdue → today
            item(5, .habit, rule: "1234567"),
            item(6, .habit, rule: "1"),                      // Sundays only → not today
            item(7, .task, due: at(23, 9)),                  // Monday → coming up
            item(8, .task, due: at(30, 9)),                  // 10 days out → hidden
            item(9, .task, done: at(19, 10)),                // done yesterday → hidden
            item(10, .task, done: at(20, 10)),               // done today → shown
            item(11, .task, focus: true, due: at(22, 9)),    // focus but due Sunday → coming up
        ]
        let g = TodayGrouping.group(items, now: now, calendar: cal)
        #expect(g.focus.map(\.id) == [1])
        #expect(Set(g.tasks.map(\.id)) == [2, 3, 4, 10])
        #expect(g.tasks.last?.id == 10, "done items sink to the bottom")
        #expect(g.habits.map(\.id) == [5])
        #expect(g.comingUp.map(\.id) == [11, 7])
    }

    @Test func doItNowBumpsToTop() {
        var bumped = item(2, .task, focus: true, due: at(20, 22))
        bumped.scheduledStart = at(20, 12)
        let g = TodayGrouping.group([item(1, .task, focus: true, due: at(20, 9)), bumped], now: now, calendar: cal)
        #expect(g.focus.map(\.id) == [2, 1])
    }

    @Test func workLeftSumsUndoneTodayItems() {
        var a = item(1, .task, focus: true); a.estimateMin = 90
        var b = item(2, .task); b.estimateMin = 10
        var c = item(3, .task, done: at(20, 9)); c.estimateMin = 40
        var h = item(4, .habit, rule: "1234567"); h.estimateMin = 15
        let g = TodayGrouping.group([a, b, c, h], now: now, calendar: cal)
        #expect(g.workLeftMin(checkedHabits: []) == 115)
        #expect(g.workLeftMin(checkedHabits: [4]) == 100)
    }
}

@Suite struct HabitRuleTests {
    @Test func roundTripsAndMatches() {
        let r = HabitRule(string: "17@07:30")!
        #expect(r.weekdays == [1, 7])
        #expect(r.minute == 450)
        #expect(r.string == "17@07:30")
        #expect(HabitRule(string: "1234567")!.minute == nil)
        #expect(HabitRule(string: "garbage") == nil)
    }
}
