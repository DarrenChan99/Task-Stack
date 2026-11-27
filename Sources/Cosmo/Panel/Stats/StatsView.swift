import Charts
import CosmoCore
import SwiftUI

/// Completion stats: this week's tiles, 14-day done chart, habit streaks, snoozes.
struct StatsView: View {
    @Bindable var model: AppModel

    var body: some View {
        let week = StatsQueries.week(model.items, checks: model.checks, now: model.now)
        let days = StatsQueries.completedPerDay(model.items, checks: model.checks, now: model.now)
        let streaks = StatsQueries.streaks(model.items, checks: model.checks, now: model.now)
        let snoozes = StatsQueries.snoozes(model.items)
        VStack(alignment: .leading, spacing: 12) {
            Text("This week").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.meta)
            HStack(spacing: 8) {
                tile("Done", "\(week.doneCount)/\(max(week.plannedCount, week.doneCount))", Theme.green)
                tile("Hours", "\(Fmt.duration(week.doneMin)) / \(Fmt.duration(week.plannedMin))", Theme.text)
                tile("Snoozes", "\(snoozes.total)", snoozes.total > 0 ? Theme.amber : Theme.text)
            }
            VStack(alignment: .leading, spacing: 8) {
                section("Done per day")
                Chart(days) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("Done", d.count))
                        .foregroundStyle(Calendar.current.isDate(d.day, inSameDayAs: model.now) ? Theme.accent : Theme.accent.opacity(0.45))
                        .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                        AxisValueLabel(format: .dateTime.weekday(.narrow)).foregroundStyle(Theme.meta)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { _ in
                        AxisGridLine().foregroundStyle(Color.white.opacity(0.06))
                        AxisValueLabel().foregroundStyle(Theme.meta)
                    }
                }
                .frame(height: 110)
                .accessibilityLabel("Items done per day, last 14 days")
            }
            .padding(12).card()
            if !streaks.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    section("Habit streaks")
                    ForEach(streaks, id: \.item.id) { s in
                        HStack {
                            Text(s.item.title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail)
                            Spacer()
                            Text("\(s.days)d").font(Theme.mono(12, .semibold)).foregroundStyle(s.days > 0 ? Theme.green : Theme.meta)
                        }
                    }
                }
                .padding(12).card()
            }
            if let most = snoozes.most {
                HStack(spacing: 8) {
                    section("Most snoozed")
                    Text(most.title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                    Text("×\(most.snoozeCount)").font(Theme.mono(12, .semibold)).foregroundStyle(Theme.amber)
                }
                .padding(12).card()
            }
        }
    }

    private func section(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.9).foregroundStyle(Theme.meta)
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.meta)
            Text(value).font(Theme.mono(14, .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).card()
        .accessibilityElement(children: .combine)
    }
}
