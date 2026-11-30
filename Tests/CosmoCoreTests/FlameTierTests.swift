import Testing
@testable import CosmoCore

@Suite struct FlameTierTests {
    @Test func tierEdges() {
        let edges: [(Int, FlameTier.Tier)] = [
            (0, .outline), (-3, .outline), (1, .spark), (4, .spark), (5, .flame), (9, .flame),
            (10, .blaze), (14, .blaze), (15, .blueFlame), (19, .blueFlame), (20, .blueBlaze), (24, .blueBlaze),
            (25, .blueInferno), (29, .blueInferno), (30, .violetFlame), (34, .violetFlame),
            (35, .violetBlaze), (39, .violetBlaze), (40, .violetOrbit), (44, .violetOrbit),
            (45, .magentaCosmic), (49, .magentaCosmic), (50, .supernova), (59, .supernova),
            (60, .supernovaHalo), (365, .supernovaHalo)]
        for (d, t) in edges { #expect(FlameTier.tier(days: d) == t, "day \(d)") }
    }

    @Test func daysToNextTier() {
        #expect(FlameTier.daysToNext(days: 16) == 4)
        #expect(FlameTier.daysToNext(days: 0) == 1)
        #expect(FlameTier.daysToNext(days: 60) == nil)
    }
}
