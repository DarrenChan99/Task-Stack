import CosmoCore
import SwiftUI

/// This week + the next four, shaded along the theme's load ramp by planned work. Each day shows up to 2 pills (◆ deadline, ◇ prep,
/// ● homework, ○ event) then "+N"; every key deadline runs a 3px runway lane along the cell bottom to its ◆ cap. Click a day for details.
struct MonthView: View {
    @Bindable var model: AppModel
    @State private var open: Date?
    @State private var keyOnly = false
    @State private var highlight: Int64?

    private struct Pill: Identifiable {
        var glyph, text: String
        var color: Color
        var filled = false
        var runway: Int64?
        let id = UUID()
    }

    var body: some View {
        let cal = Calendar.current
        let days = MonthLoad.weeks(from: model.now, calendar: cal)
        let loads = Dictionary(uniqueKeysWithValues: LoadCalculator.week(model.items, events: model.events, from: days[0], days: days.count, now: model.now)
            .map { ($0.day, $0) })
        let rw = Runways.build(model.items, now: model.now, calendar: cal)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(days[0].formatted(.dateTime.month(.abbreviated).day())) – \(days.last!.formatted(.dateTime.month(.abbreviated).day()))")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.meta)
                Spacer()
                HStack(spacing: 0) {
                    ForEach([true, false], id: \.self) { k in
                        Button { keyOnly = k } label: {
                            Text(k ? "Key" : "All").font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(keyOnly == k ? Theme.text : Theme.meta)
                                .padding(.horizontal, 10).frame(height: 22)
                                .background(keyOnly == k ? Color.white.opacity(0.14) : .clear, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2).background(Color.white.opacity(0.06), in: Capsule())
            }
            legend(rw)
            HStack(spacing: 4) {
                ForEach(Array(weekdays(cal).enumerated()), id: \.offset) {
                    Text($0.element).font(Theme.mono(10)).foregroundStyle(Theme.meta).frame(maxWidth: .infinity)
                }
            }
            ForEach(0..<days.count / 7, id: \.self) { w in
                let week = Array(days[w * 7..<w * 7 + 7])
                weekLabel(week, rw, cal)
                HStack(spacing: 4) { ForEach(week, id: \.self) { cell($0, load: loads[$0], rw: rw, cal: cal) } }
            }
            if let open, let load = loads[open] {
                details(open, load: load, cal: cal).padding(12).card()
            }
        }
    }

    private func color(_ r: Runway) -> Color { Theme.runway[r.colorSlot] }

    private func chip(_ text: String, _ c: Color, id: Int64? = nil, size: CGFloat = 10.5) -> some View {
        Text(text).font(.system(size: size, weight: .semibold)).foregroundStyle(c)
            .padding(.horizontal, 7).frame(height: size + 8)
            .background(c.opacity(0.16), in: Capsule())
            .overlay { if id != nil && highlight == id { Capsule().strokeBorder(c, lineWidth: 1.5) } }
            .opacity(highlight == nil || id == nil || highlight == id ? 1 : 0.35)
    }

    /// Tap a runway to follow it through the month; the others dim. Tap again to clear.
    private func legend(_ rw: Runways.Result) -> some View {
        HStack(spacing: 6) {
            // The 4 nearest by due date; lanes get reused later in the month, so the full list can run past one row.
            let near = rw.runways.sorted { $0.due < $1.due }.prefix(4)
            ForEach(Array(near)) { r in
                Button { highlight = highlight == r.id ? nil : r.id } label: {
                    chip("● \(short(r.item.title))", color(r), id: r.id).contentShape(Capsule())
                }.buttonStyle(.plain)
            }
            let more = rw.runways.count - near.count + rw.overflow
            if more > 0 { chip("+\(more)", Theme.meta) }
        }
        .lineLimit(1)
    }

    /// One mini-pill per runway active this week, days left as of the week's first day (or today).
    @ViewBuilder private func weekLabel(_ week: [Date], _ rw: Runways.Result, _ cal: Calendar) -> some View {
        let from = max(week[0], cal.startOfDay(for: model.now))
        let active = rw.runways.filter { $0.start <= week[6] && $0.due >= from }
        let extra = rw.extra.filter { $0.start <= week[6] && $0.due >= from }.count
        if !active.isEmpty || extra > 0 {
            HStack(spacing: 4) {
                ForEach(active) { r in
                    chip("\(short(r.item.title)) \(Planner.daysLeft(r.due, now: from, calendar: cal))d", color(r), id: r.id, size: 9)
                }
                if extra > 0 { chip("+\(extra)", Theme.meta, size: 9) }
            }
            .lineLimit(1)
        }
    }

    private func pills(_ day: Date, _ load: DayLoad?, _ rw: Runways.Result, _ cal: Calendar) -> [Pill] {
        guard let load else { return [] }
        let byId = Dictionary(uniqueKeysWithValues: (rw.runways + rw.extra).map { ($0.id, $0) })
        func tint(_ id: Int64?) -> Color { id.flatMap { byId[$0] }.map(color) ?? Theme.meta }
        var out: [Pill] = []
        for i in load.items where i.kind == .deadline {
            out.append(Pill(glyph: "◆", text: short(i.title), color: i.isKey ? tint(i.id) : Theme.dim, filled: i.weight >= 3, runway: i.id))
        }
        for i in load.items where i.prepParentId != nil {
            out.append(Pill(glyph: "◇", text: short(i.title), color: tint(i.prepParentId), runway: i.prepParentId))
        }
        if !keyOnly {
            for i in load.items where i.kind == .task && i.prepParentId == nil {
                out.append(Pill(glyph: "●", text: short(i.title), color: Theme.accent))
            }
            for e in load.events { out.append(Pill(glyph: "○", text: short(e.title), color: Theme.meta)) }
        }
        return out
    }

    private func pillView(_ p: Pill) -> some View {
        HStack(spacing: 2) {
            Text(p.glyph)
            Text(p.text).lineLimit(1)
        }
        .font(.system(size: 8.5, weight: .semibold))
        .foregroundStyle(p.filled ? Color.black.opacity(0.8) : p.color)
        .padding(.horizontal, 3).frame(maxWidth: .infinity, alignment: .leading).frame(height: 13)
        .background(p.filled ? p.color : p.color.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
        .opacity(highlight == nil || p.runway == highlight ? 1 : 0.25)
    }

    /// 4 fixed slots, 3px each with a 1px gap; a runway keeps its slot all the way to its ◆ cap on the due day.
    private func lanes(_ day: Date, _ rw: Runways.Result) -> some View {
        VStack(spacing: 1) {
            ForEach(0..<Runways.lanes, id: \.self) { slot in
                if let r = rw.runways.first(where: { $0.colorSlot == slot && $0.covers(day) }) {
                    ZStack(alignment: .trailing) {
                        Rectangle().fill(color(r))
                        if day == r.due { Text("◆").font(.system(size: 6)).foregroundStyle(color(r)) }
                    }
                    .frame(height: 3)
                    .opacity(r.opacity(on: day) * (highlight == nil || highlight == r.id ? 1 : 0.2))
                } else { Color.clear.frame(height: 3) }
            }
        }
        .padding(.horizontal, 3)
    }

    private func shade(_ minutes: Int) -> some ShapeStyle {
        let p = Theme.palette, f = MonthLoad.fraction(minutes)
        return p.rampLow.mix(with: p.rampHigh, by: f).opacity(max(0.06, 0.12 + 0.5 * f))
    }

    private func cell(_ day: Date, load: DayLoad?, rw: Runways.Result, cal: Calendar) -> some View {
        let isToday = cal.isDate(day, inSameDayAs: model.now)
        let past = day < cal.startOfDay(for: model.now)
        let monthStart = cal.component(.day, from: day) == 1
        let all = pills(day, load, rw, cal)
        return Button {
            withAnimation(.spring(duration: 0.3, bounce: 0.1)) { open = open == day ? nil : day }
        } label: {
            VStack(spacing: 2) {
                HStack(spacing: 2) {
                    if monthStart {
                        Text(day.formatted(.dateTime.month(.abbreviated))).font(.system(size: 8.5, weight: .bold)).foregroundStyle(Theme.accent)
                    }
                    Text(day.formatted(.dateTime.day())).font(Theme.mono(11, isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? Theme.text : Theme.dim)
                    Spacer(minLength: 0)
                    if all.count > 2 { Text("+\(all.count - 2)").font(Theme.mono(8.5)).foregroundStyle(Theme.meta) }
                }
                .padding(.horizontal, 3)
                ForEach(all.prefix(2)) { pillView($0) }.padding(.horizontal, 2)
                Spacer(minLength: 0)
                lanes(day, rw).padding(.bottom, 3)
            }
            .padding(.top, 3)
            .frame(maxWidth: .infinity).frame(height: 70)
            .background(shade(load?.minutes ?? 0), in: RoundedRectangle(cornerRadius: 7))
            .overlay {
                if open == day { RoundedRectangle(cornerRadius: 7).strokeBorder(Color.white.opacity(0.3)) }
            }
            .opacity(past ? 0.4 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(day.formatted(.dateTime.month().day())), \(Fmt.duration(load?.minutes ?? 0)) planned"
                            + (load?.keyItems.max { $0.weight < $1.weight }.map { ", \($0.title)" } ?? ""))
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
            ForEach(load.keyItems, id: \.id) { KeyBadge(item: $0, now: model.now).frame(maxWidth: .infinity, alignment: .leading).editable($0, model) }
            ForEach(load.items.filter { !($0.kind == .deadline && $0.isKey) }, id: \.id) { i in
                row("●", i.title, Fmt.estimate(i.estimateMin), i.dueAt != nil && i.kind != .habit ? Theme.accent : Theme.dim)
                    .editable(i, model)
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
