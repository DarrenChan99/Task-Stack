import Foundation

/// Rolling month: this week + the next four, shaded by planned minutes (LoadCalculator).
public enum MonthLoad {
    /// 0…1 position on the theme's load ramp. sqrt-eased so light days still read; full at `fullScaleMin`.
    public static func fraction(_ minutes: Int) -> Double {
        min(Double(max(minutes, 0)) / Double(LoadCalculator.fullScaleMin), 1).squareRoot()
    }

    /// `count` weeks of start-of-days from the start of this week (`calendar.firstWeekday`), crossing month ends.
    public static func weeks(from now: Date, count: Int = 5, calendar: Calendar = .current) -> [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: now)!.start
        return (0..<count * 7).map { calendar.date(byAdding: .day, value: $0, to: start)! }
    }

    public static let ribbonDays = 7

    /// The open huge (weight 3) deadline this day leads up to: from today, in its final `ribbonDays` days before it.
    public static func ribbon(_ day: Date, items: [Item], now: Date, calendar: Calendar = .current) -> Item? {
        guard day >= calendar.startOfDay(for: now) else { return nil }
        return items.filter { $0.kind == .deadline && $0.weight >= 3 && $0.completedAt == nil && $0.deletedAt == nil }
            .compactMap { i in i.dueAt.map { (i, Planner.daysLeft($0, now: day, calendar: calendar)) } }
            .filter { (1...ribbonDays).contains($0.1) }
            .min { $0.1 < $1.1 }?.0
    }
}
