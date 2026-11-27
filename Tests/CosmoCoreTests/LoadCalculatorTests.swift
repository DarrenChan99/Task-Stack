import Foundation
import Testing
@testable import CosmoCore

@Suite struct LoadCalculatorTests {
    let cal = Calendar.current
    var now: Date { cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))! }
    func at(_ day: Int, _ h: Int = 10) -> Date { cal.date(byAdding: .day, value: day, to: cal.date(bySettingHour: h, minute: 0, second: 0, of: now)!)! }
    func item(_ est: Int, kind: ItemKind = .task, due: Date? = nil, rule: String? = nil, done: Date? = nil) -> Item {
        var i = Item(kind: kind, title: "x", estimateMin: est, dueAt: due, habitRule: rule)
        i.completedAt = done
        return i
    }

    @Test func bandsSwitchAtNinetyAndTwoTenMinutes() {
        #expect(LoadCalculator.band(89) == .light)
        #expect(LoadCalculator.band(90) == .medium)
        #expect(LoadCalculator.band(210) == .medium)
        #expect(LoadCalculator.band(211) == .heavy)
    }

    @Test func sumsEstimatesOfItemsDueEachDay() {
        let days = LoadCalculator.week([item(60, due: at(1)), item(30, due: at(1, 20)), item(45, due: at(3)), item(99, due: at(9))],
                                       from: now, now: now)
        #expect(days.count == 7)
        #expect(days.map(\.minutes) == [0, 90, 0, 45, 0, 0, 0])
        #expect(days[1].items.count == 2)
    }

    @Test func todayCarriesUndatedAndOverdueOpenWorkButNotOldDoneWork() {
        let days = LoadCalculator.week([item(20), item(30, due: at(-2)), item(40, due: at(-2), done: at(-1)), item(15, done: now)],
                                       from: now, now: now)
        #expect(days[0].minutes == 20 + 30 + 15)
    }

    @Test func habitsCountOnTheirWeekdays() {
        let wd = cal.component(.weekday, from: at(2))
        let days = LoadCalculator.week([item(15, kind: .habit, rule: "1234567"), item(30, kind: .habit, rule: "\(wd)")], from: now, now: now)
        #expect(days.map(\.minutes) == [15, 15, 45, 15, 15, 15, 15])
    }

    @Test func deletedItemsDontCount() {
        var gone = item(60, due: at(1))
        gone.deletedAt = now
        #expect(LoadCalculator.week([gone], from: now, now: now)[1].minutes == 0)
    }

    @Test func pastWeekCountsOnlyDatedItems() {
        let last = LoadCalculator.week([item(20), item(50, due: at(-3))], from: at(-7), now: now)
        #expect(last.map(\.minutes).reduce(0, +) == 50)
    }

    @Test func timedMeetingsAddToTheirDayAllDayDoNot() {
        let meet = CalendarEvent(id: "m", title: "Team sync", start: at(2, 9), end: at(2, 10))
        let allDay = CalendarEvent(id: "h", title: "Holiday", start: at(2, 0), end: at(3, 0), isAllDay: true)
        let days = LoadCalculator.week([item(30, due: at(2))], events: [meet, allDay], from: now, now: now)
        #expect(days[2].minutes == 90)
        #expect(days[2].items.count == 1)
    }
}
