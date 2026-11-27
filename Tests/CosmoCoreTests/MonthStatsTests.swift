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

    @Test func gridPadsToMondayWeeks() {
        var c = cal; c.firstWeekday = 2
        let grid = MonthLoad.grid(month: at(26, 12), calendar: c)
        #expect(grid.count % 7 == 0)
        #expect(grid.prefix(6).allSatisfy { $0 == nil })           // Nov 1 2026 is a Sunday
        #expect(grid[6] == c.startOfDay(for: at(1, 12)))
        #expect(grid.compactMap { $0 }.count == 30)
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
