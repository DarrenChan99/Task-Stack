import ApplicationServices
import CosmoCore
import SwiftUI

/// Focused / Drifted / Done for a day, week or month; when you focused this week; where the time went; habit streaks.
struct StatsView: View {
    enum Range: String, CaseIterable { case day = "Day", week = "Week", month = "Month" }

    @Bindable var model: AppModel
    @AppStorage("statsRange") private var range = Range.week

    var body: some View {
        let cal = Calendar.current
        let interval = range == .day
            ? DateInterval(start: cal.startOfDay(for: model.now), duration: 86_400)
            : cal.dateInterval(of: range == .week ? .weekOfYear : .month, for: model.now)!
        let segs = (try? model.store.segments(from: interval.start, to: interval.end)) ?? []
        let act = StatsQueries.activity(segs)
        let week = cal.dateInterval(of: .weekOfYear, for: model.now)!
        let weekSegs = range == .week ? segs : ((try? model.store.segments(from: week.start, to: week.end)) ?? [])
        let streaks = StatsQueries.streaks(model.items, checks: model.checks, now: model.now)
        VStack(alignment: .leading, spacing: 12) {
            AccessibilityBanner()
            Picker("Range", selection: $range) { ForEach(Range.allCases, id: \.self) { Text($0.rawValue) } }
                .pickerStyle(.segmented).labelsHidden()
            HStack(spacing: 8) {
                tile("Focused", Fmt.duration(act.focusedMin), Theme.green)
                tile("Drifted", Fmt.duration(act.driftedMin), act.driftedMin > 0 ? Theme.red : Theme.text)
                tile("Done", "\(done(in: interval))", Theme.text)
            }
            HStack(spacing: 10) {
                FlameView(days: model.focus.days, progress: model.focus.todayMin >= model.focusGoalMin ? 1 : Double(model.focus.todayMin) / Double(max(model.focusGoalMin, 1)), size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text((model.focus.days == 1 ? "1-day focus streak" : "\(model.focus.days)-day focus streak")
                         + (model.focus.days > 0 ? " · \(FlameTier.tier(days: model.focus.days).name)" : "")).font(.system(size: 13, weight: .semibold))
                    Text("\(Fmt.duration(model.focus.todayMin)) of \(Fmt.duration(model.focusGoalMin)) today")
                        .font(Theme.mono(11)).foregroundStyle(Theme.meta)
                }
                Spacer()
            }
            .padding(12).card()
            .accessibilityElement(children: .combine)
            FocusInsight(model: model)
            if let line = (try? model.store.setting("statsSummary")) ?? nil, !line.isEmpty {
                HStack(spacing: 10) {
                    MascotView(state: .talk, scale: 2)
                    Text(line).font(.system(size: 13)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
            }
            VStack(alignment: .leading, spacing: 8) {
                section("When you focused")
                FocusBars(days: (0..<7).map { cal.date(byAdding: .day, value: $0, to: week.start)! }, segments: weekSegs, now: model.now)
                    .frame(height: 150)
            }
            .padding(12).card()
            VStack(alignment: .leading, spacing: 8) {
                section("Longest focus streak")
                bar(Double(act.longestFocusMin) / 240, Theme.green, Fmt.duration(act.longestFocusMin))   // full at 4h
            }
            .padding(12).card()
            if !act.byCategory.isEmpty {
                let top = Double(act.byCategory.first!.minutes)
                VStack(alignment: .leading, spacing: 6) {
                    section("Where the time went")
                    ForEach(act.byCategory.filter { $0.minutes > 0 }.prefix(6), id: \.category) { c in   // under a minute rounds to "0m": noise
                        HStack(spacing: 8) {
                            Text(c.category).font(.system(size: 12)).frame(width: 64, alignment: .leading).lineLimit(1)
                            bar(Double(c.minutes) / max(top, 1), Self.color(c.category), Fmt.duration(c.minutes))
                        }
                    }
                }
                .padding(12).card()
            } else {
                Text("Activity shows up here once Cosmo has seen you work for a bit.")
                    .font(.system(size: 12)).foregroundStyle(Theme.meta).padding(12).frame(maxWidth: .infinity, alignment: .leading).card()
            }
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
        }
    }

    static func color(_ category: String) -> Color {
        switch category {
        case "Code": Theme.green
        case "YouTube", "Video", "Social", "Games": Theme.red
        case "School": Color(hex: 0x8AB4FF)
        case "CAD": Theme.amber
        case "Chat": Color(hex: 0xC49BFF)
        default: Theme.meta
        }
    }

    /// Items completed plus habits checked in the range.
    private func done(in interval: DateInterval) -> Int {
        let items = model.items.filter { $0.deletedAt == nil && $0.completedAt.map(interval.contains) == true }.count
        var checks = 0, day = interval.start
        while day < interval.end && day <= model.now {
            checks += model.checks[Store.dayKey(day)]?.count ?? 0
            day = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        }
        return items + checks
    }

    private func bar(_ fraction: Double, _ color: Color, _ label: String) -> some View {
        HStack(spacing: 8) {
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.08))
                    Capsule().fill(color).frame(width: max(4, g.size.width * min(1, fraction)))
                }
            }
            .frame(height: 6)
            Text(label).font(Theme.mono(11)).foregroundStyle(Theme.meta).frame(width: 48, alignment: .trailing)
        }
    }

    private func section(_ s: String) -> some View {
        Text(s.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(0.9).foregroundStyle(Theme.meta)
    }

    private func tile(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.meta)
            Text(value).font(Theme.mono(15, .semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12).card()
        .accessibilityElement(children: .combine)
    }
}

/// One 22pt rounded bar per day, 8a at the top to midnight at the bottom; dashed lines at 12p, 4p, 8p.
private struct FocusBars: View {
    let days: [Date]
    let segments: [ActivitySegment]
    let now: Date

    var body: some View {
        let cal = Calendar.current
        GeometryReader { g in
            let h = g.size.height - 16
            let span = FocusGradient.dayEnd - FocusGradient.dayStart
            ZStack(alignment: .topLeading) {
                ForEach([12.0, 16, 20], id: \.self) { hr in
                    Path { p in
                        let y = (hr - FocusGradient.dayStart) / span * h
                        p.move(to: CGPoint(x: 0, y: y)); p.addLine(to: CGPoint(x: g.size.width, y: y))
                    }
                    .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
                }
                HStack(alignment: .top, spacing: 0) {
                    ForEach(days, id: \.self) { day in
                        VStack(spacing: 4) {
                            ZStack(alignment: .top) {
                                Color.clear
                                if let bar = FocusGradient.bar(segments.filter { cal.isDate($0.start, inSameDayAs: day) }, day: day, calendar: cal) {
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(fill(bar))
                                        .frame(width: 22, height: max(4, (bar.end - bar.start) / span * h))
                                        .offset(y: (bar.start - FocusGradient.dayStart) / span * h)
                                }
                            }
                            .frame(height: h)
                            Text(day.formatted(.dateTime.weekday(.narrow))).font(Theme.mono(10))
                                .foregroundStyle(cal.isDate(day, inSameDayAs: now) ? Theme.text : Theme.meta)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .accessibilityLabel("When you focused this week")
    }

    private func fill(_ bar: FocusGradient.Bar) -> AnyShapeStyle {
        guard !bar.stops.isEmpty else { return AnyShapeStyle(Color.white.opacity(0.15)) }
        return AnyShapeStyle(LinearGradient(stops: bar.stops.map { .init(color: $0.verdict == .on ? Theme.green : Theme.red, location: $0.at) },
                                            startPoint: .top, endPoint: .bottom))
    }
}

/// Without Accessibility Cosmo can't read window titles, so Stats and Lock in go half-blind. Shown until granted.
struct AccessibilityBanner: View {
    var body: some View {
        if !AXIsProcessTrusted() {
            HStack(spacing: 10) {
                Image(systemName: "eye.slash").foregroundStyle(Theme.amber)
                Text("Cosmo can't see window titles, so Stats misses what you work on.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Allow") {
                    _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                .buttonStyle(CosmoButtonStyle(height: 26, fontSize: 12))
            }
            .padding(10).background(Theme.amber.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.amber.opacity(0.35)))
        }
    }
}

/// "You focus best 7–9pm; lock in then?" from the last 14 days. One tap adds a daily Lock in schedule for that window.
private struct FocusInsight: View {
    @Bindable var model: AppModel
    @State private var schedules: [LockInSchedule] = []

    var body: some View {
        let segs = (try? model.store.segments(from: model.now.addingTimeInterval(-14 * 86_400), to: model.now)) ?? []
        Group {
            if let h = StatsQueries.bestFocusWindow(segs, now: model.now),
               !schedules.contains(where: { $0.startMin <= h * 60 && $0.endMin >= (h + 2) * 60 }) {
                HStack(spacing: 10) {
                    Text("You focus best \(StatsQueries.hourRange(h)); lock in then?")
                        .font(.system(size: 13)).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Lock in then") {
                        schedules.append(LockInSchedule(weekdays: "1234567", startMin: h * 60, endMin: (h + 2) * 60))
                        try? model.store.replaceLockInSchedules(schedules)
                        model.onLockInSettingsChanged()
                    }
                    .buttonStyle(CosmoButtonStyle(kind: .primary, height: 28, fontSize: 12))
                }
                .padding(12).card()
            }
        }
        .onAppear { schedules = (try? model.store.lockInSchedules()) ?? [] }
    }
}
