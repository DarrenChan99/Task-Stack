import CosmoCore
import SwiftUI

/// Seven days from today: planned load per day as a bar, tap a day to see what's on it.
struct WeekView: View {
    @Bindable var model: AppModel
    @State private var open: Date?

    var body: some View {
        let cal = Calendar.current
        let days = LoadCalculator.week(model.items, events: model.events, from: model.now, now: model.now)
        let last = LoadCalculator.week(model.items, from: cal.date(byAdding: .day, value: -7, to: model.now)!, now: model.now)
        VStack(alignment: .leading, spacing: 10) {
            Text(range(days)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.meta)
            VStack(spacing: 2) {
                ForEach(days) { d in
                    DayRow(load: d, events: d.events, now: model.now,
                           isToday: cal.isDate(d.day, inSameDayAs: model.now), open: open == d.day)
                        .onTapGesture { withAnimation(.spring(duration: 0.3, bounce: 0.1)) { open = open == d.day ? nil : d.day } }
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.duration(days.map(\.minutes).reduce(0, +))).font(Theme.mono(15, .semibold))
                Text("planned this week").font(.system(size: 12)).foregroundStyle(Theme.meta)
                Spacer()
                Text("last week \(Fmt.duration(last.map(\.minutes).reduce(0, +)))").font(Theme.mono(11)).foregroundStyle(Theme.meta)
            }
            .padding(12).card()
        }
    }

    private func range(_ days: [DayLoad]) -> String {
        guard let a = days.first?.day, let b = days.last?.day else { return "" }
        return "\(a.formatted(.dateTime.month(.abbreviated).day())) – \(b.formatted(.dateTime.day()))"
    }
}

private struct DayRow: View {
    let load: DayLoad
    let events: [CalendarEvent]
    let now: Date
    let isToday: Bool
    let open: Bool

    private var color: Color {
        switch load.band { case .light: Theme.green; case .medium: Theme.amber; case .heavy: Theme.red }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(load.day.formatted(.dateTime.weekday(.abbreviated)).uppercased() + " " + load.day.formatted(.dateTime.day()))
                    .font(Theme.mono(11)).foregroundStyle(isToday ? Theme.text : Theme.meta)
                    .frame(width: 50, alignment: .leading)
                HStack(spacing: 6) {
                    if let k = load.keyItems.max(by: { $0.weight < $1.weight }) { KeyBadge(item: k, now: now, compact: true).layoutPriority(1) }
                    Text(summary).font(.system(size: 12)).foregroundStyle(load.band == .heavy ? Theme.red : Theme.dim).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(color)
                            .frame(width: g.size.width * min(1, Double(load.minutes) / Double(LoadCalculator.fullScaleMin)))
                    }
                }
                .frame(width: 84, height: 5)
                Text(load.minutes == 0 ? "–" : Fmt.duration(load.minutes)).font(Theme.mono(11))
                    .frame(width: 44, alignment: .trailing)
            }
            if open {
                ForEach(events, id: \.id) { e in
                    line("○", e.title, e.isAllDay ? "all day" : Fmt.time(e.start), dim: true).opacity(0.7)
                }
                ForEach(load.keyItems, id: \.id) { KeyBadge(item: $0, now: now).padding(.leading, 60) }
                ForEach(load.items.filter { !($0.kind == .deadline && $0.isKey) }, id: \.id) { i in
                    line("●", i.title, Fmt.estimate(i.estimateMin), dim: i.completedAt != nil,
                         glyph: i.dueAt != nil && i.kind != .habit ? Theme.accent : Theme.dim)
                }
                if events.isEmpty && load.items.isEmpty {
                    Text("Nothing planned").font(.system(size: 12)).foregroundStyle(Theme.meta).padding(.leading, 60)
                }
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .background(isToday ? Color.white.opacity(0.06) : .clear, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            if load.band == .heavy { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.red.opacity(0.8)) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var summary: String {
        if load.band == .heavy { return load.why.map { "Heavy · \($0)" } ?? "Heavy day" }
        let n = load.items.count + events.count - (load.keyItems.isEmpty ? 0 : 1)
        if !load.keyItems.isEmpty { return n == 0 ? "" : "+\(n)" }
        return n == 0 ? "Free" : "\(n) thing\(n == 1 ? "" : "s")"
    }

    private func line(_ g: String, _ title: String, _ trail: String, dim: Bool, glyph: Color = Theme.dim) -> some View {
        HStack(spacing: 8) {
            Text(g).font(.system(size: 9)).foregroundStyle(glyph)
            Text(title).font(.system(size: 12)).lineLimit(1).truncationMode(.tail)
                .foregroundStyle(dim ? Theme.meta : Theme.text).frame(maxWidth: .infinity, alignment: .leading)
            Text(trail).font(Theme.mono(11)).foregroundStyle(Theme.meta)
        }
        .padding(.leading, 60)
    }
}
