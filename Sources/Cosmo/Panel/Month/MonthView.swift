import CosmoCore
import SwiftUI

/// This month as a grid shaded along the theme's load ramp by planned hours (meetings included); deadline days get a
/// 1px accent outline. Click a day for details.
struct MonthView: View {
    @Bindable var model: AppModel
    @State private var open: Date?

    var body: some View {
        let cal = Calendar.current
        let grid = MonthLoad.grid(month: model.now, calendar: cal)
        let first = grid.compactMap { $0 }.first!
        let loads = Dictionary(uniqueKeysWithValues: LoadCalculator.week(model.items, events: model.events, from: first, days: grid.compactMap { $0 }.count, now: model.now)
            .map { ($0.day, $0) })
        VStack(alignment: .leading, spacing: 10) {
            Text(model.now.formatted(.dateTime.month(.wide).year())).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.meta)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(weekdays(cal).enumerated()), id: \.offset) { Text($0.element).font(Theme.mono(10)).foregroundStyle(Theme.meta) }
                ForEach(Array(grid.enumerated()), id: \.offset) { _, day in
                    if let day {
                        cell(day, load: loads[day], cal: cal)
                    } else {
                        Color.clear.frame(height: 34)
                    }
                }
            }
            if let open, let load = loads[open] {
                details(open, load: load, cal: cal).padding(12).card()
            }
        }
    }

    /// A day with an item due on it. Meetings are load context, not marks.
    private func marked(_ day: Date, _ load: DayLoad?, _ cal: Calendar) -> Bool {
        load?.items.contains { $0.kind != .habit && $0.dueAt.map { cal.isDate($0, inSameDayAs: day) } == true } ?? false
    }

    private func shade(_ minutes: Int) -> some ShapeStyle {
        let p = Theme.palette, f = MonthLoad.fraction(minutes)
        return p.rampLow.mix(with: p.rampHigh, by: f).opacity(max(0.06, 0.12 + 0.5 * f))
    }

    private func cell(_ day: Date, load: DayLoad?, cal: Calendar) -> some View {
        let isToday = cal.isDate(day, inSameDayAs: model.now)
        let mark = marked(day, load, cal)
        return Button {
            withAnimation(.spring(duration: 0.3, bounce: 0.1)) { open = open == day ? nil : day }
        } label: {
            Text(day.formatted(.dateTime.day())).font(Theme.mono(11, isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.text : Theme.dim)
            .frame(maxWidth: .infinity).frame(height: 34)
            .background(shade(load?.minutes ?? 0), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                if mark { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent.opacity(0.9), lineWidth: 1) }
                else if open == day { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.3)) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(.dateTime.month().day())), \(Fmt.duration(load?.minutes ?? 0)) planned")
    }

    private func details(_ day: Date, load: DayLoad, cal: Calendar) -> some View {
        let events = model.events.filter { cal.isDate($0.start, inSameDayAs: day) }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(load.minutes == 0 ? "Free" : Fmt.duration(load.minutes)).font(Theme.mono(12)).foregroundStyle(Theme.meta)
            }
            ForEach(events, id: \.id) { e in row("○", e.title, e.isAllDay ? "all day" : Fmt.time(e.start), Theme.meta).opacity(0.7) }
            ForEach(load.items, id: \.id) { i in
                row("●", i.title, Fmt.estimate(i.estimateMin), i.dueAt != nil && i.kind != .habit ? Theme.accent : Theme.dim)
            }
            if events.isEmpty && load.items.isEmpty {
                Text("Nothing planned").font(.system(size: 12)).foregroundStyle(Theme.meta)
            }
        }
    }

    private func row(_ g: String, _ title: String, _ trail: String, _ glyph: Color) -> some View {
        HStack(spacing: 8) {
            Text(g).font(.system(size: 9)).foregroundStyle(glyph)
            Text(title).font(.system(size: 12)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            Text(trail).font(Theme.mono(11)).foregroundStyle(Theme.meta)
        }
    }

    private func weekdays(_ cal: Calendar) -> [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { s[(cal.firstWeekday - 1 + $0) % 7] }
    }
}
