import Foundation
import Testing
@testable import CosmoCore

@Suite struct StatsQueriesTests {
    let cal = Calendar.current
    var now: Date { cal.date(bySettingHour: 12, minute: 0, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))! }
    func at(_ day: Int, _ h: Int = 10) -> Date { cal.date(byAdding: .day, value: day, to: cal.date(bySettingHour: h, minute: 0, second: 0, of: now)!)! }
    func key(_ day: Int) -> String { Store.dayKey(at(day)) }
    func item(_ id: Int64, _ est: Int = 30, kind: ItemKind = .task, due: Date? = nil, done: Date? = nil, snoozes: Int = 0) -> Item {
        var i = Item(kind: kind, title: "t\(id)", estimateMin: est, dueAt: due, habitRule: kind == .habit ? "1234567" : nil)
        i.id = id; i.completedAt = done; i.snoozeCount = snoozes
        return i
    }

    @Test func completedPerDayCoversFourteenDaysOldestFirst() {
        let items = [item(1, done: at(0)), item(2, done: at(0, 8)), item(3, done: at(-13)), item(4, done: at(-14)), item(5)]
        let days = StatsQueries.completedPerDay(items, checks: [key(-1): [9]], now: now)
        #expect(days.count == 14)
        #expect(days.first!.count == 1)          // 13 days ago
        #expect(days.last!.count == 2)           // today
        #expect(days[12].count == 1)             // yesterday's habit check counts as done
        #expect(cal.isDate(days.last!.day, inSameDayAs: now))
    }

    @Test func plannedVersusDoneThisWeek() {
        let week = cal.dateInterval(of: .weekOfYear, for: now)!
        let inWeek = week.start.addingTimeInterval(3600 * 10)
        let items = [item(1, 60, due: inWeek, done: inWeek), item(2, 30, due: inWeek), item(3, 45, due: week.end.addingTimeInterval(3600))]
        let w = StatsQueries.week(items, checks: [:], now: now)
        #expect(w.doneMin == 60)
        #expect(w.plannedMin >= 90)              // the two dated in-week items (today may also carry undated work)
        #expect(w.doneCount == 1)
    }

    @Test func habitStreakCountsBackFromYesterdayWhenTodayIsOpen() {
        let h = item(7, 15, kind: .habit)
        let checks: [String: Set<Int64>] = [key(-1): [7], key(-2): [7], key(-3): [7], key(-5): [7]]
        #expect(StatsQueries.streaks([h], checks: checks, now: now).first?.days == 3)
        var withToday = checks; withToday[key(0)] = [7]
        #expect(StatsQueries.streaks([h], checks: withToday, now: now).first?.days == 4)
    }

    @Test func mostSnoozedAndTotal() {
        let items = [item(1, snoozes: 2), item(2, snoozes: 5), item(3)]
        let s = StatsQueries.snoozes(items)
        #expect(s.total == 7)
        #expect(s.most?.id == 2)
        #expect(StatsQueries.snoozes([item(3)]).most == nil)
    }
}

@Suite struct FocusWindowTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    func at(_ d: Int, _ h: Double) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: d))!.addingTimeInterval(h * 3600) }
    func seg(_ d: Int, _ a: Double, _ b: Double, _ v: Verdict = .on) -> ActivitySegment {
        ActivitySegment(start: at(d, a), end: at(d, b), app: "Xcode", bundleId: "x", category: "Code", verdict: v)
    }

    @Test func bestTwoHourWindowOverTwoWeeks() {
        let now = at(28, 12)
        var segs = (20...27).map { seg($0, 19, 21) }               // evenings, 8 × 2h
        segs += [seg(27, 9, 12), seg(26, 9, 10)]                     // some mornings
        segs += [seg(25, 14, 18, .off)]                              // drift doesn't count
        segs += [seg(1, 14, 18)]                                     // Nov 1: older than 14 days
        #expect(StatsQueries.bestFocusWindow(segs, now: now, calendar: cal) == 19)
        #expect(StatsQueries.bestFocusWindow([seg(27, 19, 19.5)], now: now, calendar: cal) == nil, "under an hour of data")
        let late = (20...27).map { seg($0, 22.5, 23.9) }
        #expect(StatsQueries.bestFocusWindow(late, now: now, calendar: cal) == 22, "window ends by midnight")
    }

    @Test func hourRangeReads() {
        #expect(StatsQueries.hourRange(19) == "7–9pm")
        #expect(StatsQueries.hourRange(11) == "11am–1pm")
        #expect(StatsQueries.hourRange(9) == "9–11am")
        #expect(StatsQueries.hourRange(22) == "10pm–12am")
    }
}

@Suite struct BrowserTitleKeyTests {
    @Test func titleNamesTheSiteWhenThereIsNoAddress() {
        #expect(Classifier.key(bundleId: "company.thebrowser.dia", url: nil, title: "Never Gonna Give You Up - YouTube") == "youtube.com")
        #expect(Classifier.key(bundleId: "company.thebrowser.dia", url: nil, title: "Unit 4 Test | Quizlet") == "quizlet.com")
        #expect(Classifier.key(bundleId: "company.thebrowser.dia", url: nil, title: "Some page") == "company.thebrowser.dia")
        #expect(Classifier.key(bundleId: "company.thebrowser.dia", url: "https://github.com/x", title: "YouTube") == "github.com")
        #expect(Classifier.key(bundleId: "com.apple.Notes", url: nil) == "com.apple.Notes")
    }
}
