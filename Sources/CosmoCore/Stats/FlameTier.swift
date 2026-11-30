/// Focus-streak flame tiers: a new design every 5 days, 12 tiers, top tier at 60+.
public enum FlameTier {
    public enum Tier: Int, CaseIterable, Sendable {
        case outline, spark, flame, blaze, blueFlame, blueBlaze, blueInferno,
             violetFlame, violetBlaze, violetOrbit, magentaCosmic, supernova, supernovaHalo

        public var name: String {
            ["Not started", "Spark", "Flame", "Blaze", "Blue flame", "Blue blaze", "Blue inferno",
             "Violet flame", "Violet blaze", "Violet orbit", "Magenta cosmic", "Supernova", "Supernova halo"][rawValue]
        }
    }

    /// First day of each tier (index = rawValue).
    static let starts = [0, 1, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 60]

    public static func tier(days: Int) -> Tier {
        Tier(rawValue: starts.lastIndex { $0 <= max(days, 0) } ?? 0)!
    }

    /// Days until the next tier starts; nil at the top.
    public static func daysToNext(days: Int) -> Int? {
        let i = tier(days: days).rawValue + 1
        return i < starts.count ? starts[i] - max(days, 0) : nil
    }
}
