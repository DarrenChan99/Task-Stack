import Foundation
import Testing
@testable import CosmoCore

private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
private func at(_ d: Int, _ h: Double) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 11, day: d))!.addingTimeInterval(h * 3600)
}
private func seg(_ d: Int, _ a: Double, _ b: Double, _ v: Verdict, _ cat: String = "Code") -> ActivitySegment {
    ActivitySegment(start: at(d, a), end: at(d, b), app: cat, bundleId: "x.\(cat)", category: cat, verdict: v)
}

@Suite struct MonthLoadTests {
    @Test func rampFractionIsSqrtEasedAndCapped() {
        #expect(MonthLoad.fraction(0) == 0)
        #expect(MonthLoad.fraction(90) == 0.5)        // a quarter of full scale reads as half the ramp
        #expect(MonthLoad.fraction(360) == 1)
        #expect(MonthLoad.fraction(900) == 1)
        #expect(MonthLoad.fraction(30) < MonthLoad.fraction(60))
    }

    @Test func weeksRollFromThisWeek() {
        var c = cal; c.firstWeekday = 2
        let days = MonthLoad.weeks(from: at(29, 12), calendar: c)                 // Sun Nov 29 2026
        #expect(days.count == 35)
        #expect(days[0] == c.startOfDay(for: at(23, 12)))                         // Monday of this week
        #expect(days.contains(c.startOfDay(for: at(29, 12))))
        #expect(c.component(.month, from: days.last!) == 12)                      // crosses into December
        #expect(MonthLoad.weeks(from: at(29, 12), count: 2, calendar: c).count == 14)
    }
}

@Suite struct FocusGradientTests {
    @Test func barSpansFirstToLastActivityWithStopsPerRun() {
        let segs = [seg(26, 9, 10, .on), seg(26, 10, 10.5, .on), seg(26, 10.5, 11, .neutral), seg(26, 11, 12, .off, "YouTube"), seg(26, 12, 13, .on)]
        let bar = FocusGradient.bar(segs, day: at(26, 0), calendar: cal)!
        #expect(bar.start == 9 && bar.end == 13)
        // adjacent on segments merge; neutral gives no stops (blends)
        #expect(bar.stops == [.init(at: 0, verdict: .on), .init(at: 0.375, verdict: .on),
                              .init(at: 0.5, verdict: .off), .init(at: 0.75, verdict: .off),
                              .init(at: 0.75, verdict: .on), .init(at: 1, verdict: .on)])
        #expect(FocusGradient.bar([], day: at(26, 0), calendar: cal) == nil)
    }

    @Test func clipsToEightAmToMidnight() {
        let bar = FocusGradient.bar([seg(26, 6, 9, .on), seg(26, 23, 23.5, .off)], day: at(26, 0), calendar: cal)!
        #expect(bar.start == 8 && bar.end == 23.5)
    }
}

@Suite struct ActivityStatsTests {
    @Test func totalsLongestStreakAndCategories() {
        let segs = [seg(26, 9, 10, .on), seg(26, 10, 10 + 15.0 / 3600, .off, "Chat"), seg(26, 10 + 15.0 / 3600, 11, .on),
                    seg(26, 11, 11.5, .off, "YouTube"), seg(26, 12, 12.25, .on, "School")]
        let s = StatsQueries.activity(segs)
        #expect(s.focusedMin == 135)
        #expect(s.driftedMin == 30)
        #expect(s.longestFocusMin == 120)      // a 15s blip doesn't break the streak
        #expect(s.byCategory.map(\.category) == ["Code", "YouTube", "School", "Chat"])
        #expect(s.byCategory.first?.minutes == 120)
    }
}

@Suite struct LockInMeterTests {
    let m = 1.0 / 60     // one minute in hours
    @Test func currentRunSurvivesBlipsAndBreaksOnDrift() {
        // 10:00–10:30 on, 15s chat blip, on until 10:40.
        let segs = [seg(26, 10, 10.5, .on), seg(26, 10.5, 10.5 + 15.0 / 3600, .off, "Chat"), seg(26, 10.5 + 15.0 / 3600, 10 + 40 * m, .on)]
        #expect(Int(StatsQueries.currentRun(segs, now: at(26, 10 + 40 * m)) / 60) == 40)
        #expect(StatsQueries.currentRun(segs, now: at(26, 10 + 42 * m)) == 0)                    // nothing logged for 2 min
        let drifted = segs + [seg(26, 10 + 40 * m, 10 + 40.5 * m, .off, "YouTube")]                // 30s off, just now
        #expect(StatsQueries.currentRun(drifted, now: at(26, 10 + 40.5 * m)) == 0)
        let back = drifted + [seg(26, 10 + 40.5 * m, 10 + 45.5 * m, .on)]
        #expect(Int(StatsQueries.currentRun(back, now: at(26, 10 + 45.5 * m)) / 60) == 5)        // starts over
        #expect(StatsQueries.currentRun([], now: at(26, 10)) == 0)
    }

    @Test func levelFill() {
        #expect(Meter.levelFill(run: 0) == (0, 0))
        #expect(Meter.levelFill(run: 25 * 60) == (0, 0.5))
        #expect(Meter.levelFill(run: 50 * 60) == (1, 0))
        #expect(Meter.levelFill(run: 125 * 60) == (2, 0.5))
        #expect(Meter.levelFill(run: 60, fullMin: 2) == (0, 0.5))
    }

    @Test func focusStreakCountsGoalDays() {
        // Nov 29 noon. Goal 60: Nov 28 (2h), Nov 27 (1h), Nov 26 (30m) → 2 days; today 30m so far.
        let segs = [seg(28, 9, 11, .on), seg(27, 9, 10, .on), seg(26, 9, 9.5, .on), seg(29, 9, 9.5, .on), seg(28, 12, 15, .off)]
        let s = StatsQueries.focusStreak(segs, goalMin: 60, now: at(29, 12), calendar: cal)
        #expect(s.days == 2 && s.todayMin == 30)
        let today = StatsQueries.focusStreak(segs + [seg(29, 10, 10.5, .on)], goalMin: 60, now: at(29, 12), calendar: cal)
        #expect(today.days == 3 && today.todayMin == 60)                                          // today counts once reached
        #expect(StatsQueries.focusStreak([], goalMin: 60, now: at(29, 12), calendar: cal).days == 0)
    }
}
