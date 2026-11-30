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
}
