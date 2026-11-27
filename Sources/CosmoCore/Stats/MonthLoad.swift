import Foundation

/// Month grid: day cells padded to whole weeks, shaded by planned minutes (LoadCalculator).
public enum MonthLoad {
    /// Accent alpha per planned load. Quiet days keep a faint tint, never none.
    public static func alpha(_ minutes: Int) -> Double {
        switch minutes {
        case 0: 0.05
        case ..<LoadCalculator.mediumMin: 0.12
        case ..<150: 0.22
        case ...LoadCalculator.heavyMin: 0.34
        default: 0.50
        }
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
}
