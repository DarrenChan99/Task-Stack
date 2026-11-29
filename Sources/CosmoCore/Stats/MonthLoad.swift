import Foundation

/// Month grid: day cells padded to whole weeks, shaded by planned minutes (LoadCalculator).
public enum MonthLoad {
    /// 0…1 position on the theme's load ramp. sqrt-eased so light days still read; full at `fullScaleMin`.
    public static func fraction(_ minutes: Int) -> Double {
        min(Double(max(minutes, 0)) / Double(LoadCalculator.fullScaleMin), 1).squareRoot()
    }

    /// Start-of-day dates for the month containing `month`, nil-padded to full weeks from `calendar.firstWeekday`.
    public static func grid(month: Date, calendar: Calendar = .current) -> [Date?] {
        let first = calendar.dateInterval(of: .month, for: month)!.start
        let count = calendar.range(of: .day, in: .month, for: month)!.count
        let lead = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        cells += (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first) }
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return cells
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
