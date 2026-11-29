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

@Suite struct KeyGroupingTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }
    var now: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 13))! }
    func at(_ day: Int, _ hour: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))! }
    func item(_ id: Int64, _ kind: ItemKind, due: Date?, weight: Int = 1, parent: Int64? = nil, done: Date? = nil) -> Item {
        var i = Item(kind: kind, title: "#\(id)", dueAt: due, createdAt: at(19, 9))
        i.id = id; i.weight = weight; i.prepParentId = parent; i.completedAt = done
        return i
    }

    @Test func keyDeadlinesGetTheirOwnStripThroughTwoWeeks() {
        let items = [
            item(1, .deadline, due: at(30, 9), weight: 3),   // 10 days, Key → strip (beyond the 7-day coming up)
            item(2, .deadline, due: at(22, 9), weight: 2),   // Key, Sunday
            item(3, .deadline, due: at(20, 17), weight: 2),  // Key, today
            item(4, .deadline, due: at(23, 9), weight: 1),   // normal → generic coming up
            item(5, .deadline, due: at(12 + 20, 9), weight: 3), // Dec 2, 12 days → strip
            item(6, .deadline, due: cal.date(byAdding: .day, value: 15, to: at(20, 9))!, weight: 3), // 15 days → hidden
            item(7, .deadline, due: at(21, 9), weight: 2, done: at(20, 8)), // done → not in strip
        ]
        let g = TodayGrouping.group(items, now: now, calendar: cal)
        #expect(g.keyComing.map(\.id) == [3, 2, 1, 5])
        #expect(g.comingUp.map(\.id) == [4])
        #expect(!g.tasks.contains { $0.id == 3 })
    }

    @Test func prepBlocksDueTodayAreTheirOwnGroup() {
        let items = [
            item(1, .deadline, due: at(26, 9), weight: 3),
            item(2, .task, due: at(20, 23), parent: 1),
            item(3, .task, due: at(20, 23), parent: 1, done: at(20, 10)),  // done today still shows
            item(4, .task, due: at(20, 23)),
        ]
        let g = TodayGrouping.group(items, now: now, calendar: cal)
        #expect(g.prep.map(\.id) == [2, 3])
        #expect(g.tasks.map(\.id) == [4])
        #expect(g.workLeftMin(checkedHabits: []) == 30, "open prep counts as work left")
    }

    @Test func deadlinesAddNoWorkLeft() {
        var d = item(1, .deadline, due: at(20, 17), weight: 1); d.estimateMin = 60   // v5-converted import kept its estimate
        let g = TodayGrouping.group([d, item(2, .task, due: at(20, 18))], now: now, calendar: cal)
        #expect(g.workLeftMin(checkedHabits: []) == 15)
    }

    @Test func countdownReadsInDays() {
        #expect(TodayGrouping.countdown(at(20, 23), now: now, calendar: cal) == "TODAY")
        #expect(TodayGrouping.countdown(at(21, 8), now: now, calendar: cal) == "tomorrow")
        #expect(TodayGrouping.countdown(at(22, 8), now: now, calendar: cal) == "in 2 days")
        #expect(TodayGrouping.countdown(at(19, 8), now: now, calendar: cal) == "passed")
    }

    @Test func heavyDayNamesWhyAndKeyThings() {
        var a = item(1, .task, due: at(20, 20)); a.estimateMin = 120; a.title = "Essay"
        var b = item(2, .task, due: at(20, 21), parent: 9); b.estimateMin = 90; b.title = "SAT prep · 6 days"
        var c = item(3, .task, due: at(20, 22)); c.estimateMin = 20
        var k = item(4, .deadline, due: at(20, 9), weight: 2); k.title = "Driving Test"
        let d = LoadCalculator.week([a, b, c, k], from: now, days: 1, now: now, calendar: cal)[0]
        #expect(d.band == .heavy)
        #expect(d.why == "Essay 2h · SAT prep · 6 days 90m")
        #expect(d.keyItems.map(\.id) == [4])
        let light = LoadCalculator.week([c], from: now, days: 1, now: now, calendar: cal)[0]
        #expect(light.why == nil)
    }

    @Test func hugeDeadlineRibbonCoversTheWeekLeadingUp() {
        let sat = item(1, .deadline, due: at(28, 9), weight: 3)
        let big = item(2, .deadline, due: at(24, 9), weight: 2)
        let day = { (d: Int) in cal.startOfDay(for: at(d, 12)) }
        #expect(MonthLoad.ribbon(day(25), items: [sat, big], now: now, calendar: cal)?.id == 1)
        #expect(MonthLoad.ribbon(day(21), items: [sat], now: now, calendar: cal)?.id == 1)
        #expect(MonthLoad.ribbon(day(20), items: [sat], now: now, calendar: cal) == nil, "8 days out: before the ribbon")
        #expect(MonthLoad.ribbon(day(28), items: [sat], now: now, calendar: cal) == nil, "the day itself gets the ◆")
        #expect(MonthLoad.ribbon(day(23), items: [big], now: now, calendar: cal) == nil, "big ones get no ribbon")
    }
}
