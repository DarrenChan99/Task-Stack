import CosmoCore
import SwiftUI

/// This week + the next four as a grid shaded along the theme's load ramp by planned work. Key deadlines get ◆ + a short label, other due
/// days a 1px accent outline; the week before a huge one carries a countdown ribbon. Click a day for details.
struct MonthView: View {
    @Bindable var model: AppModel
    @State private var open: Date?

    var body: some View {
        let cal = Calendar.current
        let days = MonthLoad.weeks(from: model.now, calendar: cal)
        let loads = Dictionary(uniqueKeysWithValues: LoadCalculator.week(model.items, events: model.events, from: days[0], days: days.count, now: model.now)
            .map { ($0.day, $0) })
        VStack(alignment: .leading, spacing: 10) {
            Text("\(days[0].formatted(.dateTime.month(.abbreviated).day())) – \(days.last!.formatted(.dateTime.month(.abbreviated).day()))")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.meta)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 4) {
                ForEach(Array(weekdays(cal).enumerated()), id: \.offset) { Text($0.element).font(Theme.mono(10)).foregroundStyle(Theme.meta) }
                ForEach(days, id: \.self) { cell($0, load: loads[$0], cal: cal) }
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
        let past = day < cal.startOfDay(for: model.now)
        let monthStart = cal.component(.day, from: day) == 1
        let key = load?.keyItems.max { $0.weight < $1.weight }
        let mark = key == nil && marked(day, load, cal)
        let ribbon = MonthLoad.ribbon(day, items: model.items, now: model.now, calendar: cal)
        return Button {
            withAnimation(.spring(duration: 0.3, bounce: 0.1)) { open = open == day ? nil : day }
        } label: {
            VStack(spacing: 1) {
                if monthStart {
                    Text(day.formatted(.dateTime.month(.abbreviated))).font(.system(size: 8.5, weight: .bold)).foregroundStyle(Theme.accent)
                }
                Text(day.formatted(.dateTime.day())).font(Theme.mono(11, isToday ? .bold : .regular))
                    .foregroundStyle(isToday ? Theme.text : Theme.dim)
                if let key {
                    Text("◆ " + short(key.title)).font(.system(size: 8.5, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(KeyBadge.color(key.weight))
                }
            }
            .frame(maxWidth: .infinity).frame(height: 40)
            .overlay(alignment: .bottom) {
                if let ribbon, let due = ribbon.dueAt {
                    Capsule().fill(Theme.accent.opacity(0.85)).frame(height: 3).padding(.horizontal, 5).padding(.bottom, 3)
                        .help("\(ribbon.title) \(TodayGrouping.countdown(due, now: day, calendar: cal))")
                }
            }
            .background(shade(load?.minutes ?? 0), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                if mark { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.accent.opacity(0.9), lineWidth: 1) }
                else if open == day { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.3)) }
            }
            .opacity(past ? 0.4 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(.dateTime.month().day())), \(Fmt.duration(load?.minutes ?? 0)) planned"
                            + (key.map { ", \($0.title)" } ?? ""))
    }

    private func details(_ day: Date, load: DayLoad, cal: Calendar) -> some View {
        let events = load.events
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())).font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(load.minutes == 0 ? "Free" : Fmt.duration(load.minutes)).font(Theme.mono(12)).foregroundStyle(Theme.meta)
            }
            ForEach(events, id: \.id) { e in row("○", e.title, e.isAllDay ? "all day" : Fmt.time(e.start), Theme.meta).opacity(0.7) }
            ForEach(load.keyItems, id: \.id) { KeyBadge(item: $0, now: model.now) }
            ForEach(load.items.filter { !($0.kind == .deadline && $0.isKey) }, id: \.id) { i in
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

    /// "Driving Test" → "Driving", "SAT" → "SAT": first word, at most 7 characters.
    private func short(_ title: String) -> String {
        let w = title.split(separator: " ").first.map(String.init) ?? title
        return w.count > 7 ? String(w.prefix(6)) + "…" : w
    }

    private func weekdays(_ cal: Calendar) -> [String] {
        let s = cal.veryShortStandaloneWeekdaySymbols
        return (0..<7).map { s[(cal.firstWeekday - 1 + $0) % 7] }
    }
}
