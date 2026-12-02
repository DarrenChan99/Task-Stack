import CosmoCore
import SwiftUI

/// Where the check-in opens: `.lockIn` is page 2; every other step lives on page 1 (the weigh/sort/big quick-question cards).
enum CheckInStep: Int, CaseIterable { case plan, weigh, sort, big, lockIn }

/// The daily check-in, an overlay inside the panel like Settings, in two pages: Overview (what's coming, the next 7 days, quick
/// questions) and Lock in on (today's timeline, focus picks, streak). The mascot says the top two talking points.
/// Lines come from the template at once; the model's lines swap in if they arrive within 6s (and are cached for the day).
struct CheckInView: View {
    @Bindable var model: AppModel
    @State private var facts = CheckInBrief.Facts()
    @State private var lines = CheckInBrief.template(.init())
    @State private var draft = ""
    @State private var added: [String] = []
    @State private var page = 0
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if page == 0 { overview } else { lockIn }
            HStack {
                if page == 0 {
                    Button("Skip today") { model.finishCheckIn() }.buttonStyle(CosmoButtonStyle(kind: .plain, height: 32, fontSize: 12))
                } else {
                    Button { page = 0 } label: { Image(systemName: "chevron.left") }
                        .buttonStyle(CosmoButtonStyle(kind: .plain, height: 32, fontSize: 12))
                }
                Spacer()
                HStack(spacing: 5) {
                    ForEach(0..<2, id: \.self) { p in
                        Capsule().fill(p == page ? Theme.accent : Color.white.opacity(0.2)).frame(width: p == page ? 14 : 6, height: 6)
                    }
                }
                Spacer()
                if page == 1 {
                    Button("Lock in now") {
                        if !model.lockedIn { model.onToggleLockIn() }
                        model.finishCheckIn()
                    }.buttonStyle(CosmoButtonStyle(height: 32, fontSize: 12))
                    Button("Let's go") { model.finishCheckIn() }.buttonStyle(CosmoButtonStyle(kind: .primary, height: 32, fontSize: 12))
                } else {
                    Button("Next") { page = 1 }.buttonStyle(CosmoButtonStyle(kind: .primary, height: 32, fontSize: 12))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: page)
        .onAppear(perform: load)
    }

    // MARK: Page 1 · Overview

    private var rw: Runways.Result { Runways.build(model.items, now: model.now) }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                MascotView(state: .talk, scale: 3)
                Text(lines.plan).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .card(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent.opacity(0.35)))
            }
            if !rw.runways.isEmpty {
                section("COMING UP")
                HStack(spacing: 6) { ForEach(rw.runways.prefix(4)) { comingUp($0) } }
            }
            section("NEXT 7 DAYS")
            weekStrip
            weighCard
            sortCard
            bigCard
        }
    }

    private func section(_ t: String) -> some View {
        Text(t).font(Theme.mono(10)).foregroundStyle(Theme.meta)
    }

    private func comingUp(_ r: Runway) -> some View {
        let cal = Calendar.current
        let days = Planner.daysLeft(r.due, now: model.now, calendar: cal)
        let prep = model.items.filter { $0.prepParentId == r.id && $0.deletedAt == nil }
        let span = max(r.due.timeIntervalSince(r.start), 1)
        let done = min(max(cal.startOfDay(for: model.now).timeIntervalSince(r.start) / span, 0), 1)
        let c = Theme.runway[r.colorSlot]
        return VStack(alignment: .leading, spacing: 3) {
            Text("\(days)d").font(Theme.mono(17, .bold)).foregroundStyle(c)
            Text(r.item.title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
            Text(prep.isEmpty ? "due \(r.due.formatted(r.due.timeIntervalSince(model.now) < 6 * 86_400 ? .dateTime.weekday(.abbreviated) : .dateTime.weekday(.abbreviated).month(.abbreviated).day()))" : "prep \(prep.filter { $0.completedAt != nil }.count)/\(prep.count)").font(Theme.mono(9)).foregroundStyle(Theme.meta)
            GeometryReader { g in
                Capsule().fill(Color.white.opacity(0.1))
                Capsule().fill(c).frame(width: g.size.width * done)
            }.frame(height: 3)
        }
        .padding(8).frame(maxWidth: .infinity, alignment: .leading).card(10)
    }

    /// One column per day: load bar, ◆ for key dates, a dot per homework item; runway lanes underneath (same slots as Month).
    private var weekStrip: some View {
        let today = Calendar.current.startOfDay(for: model.now)
        let week = LoadCalculator.week(model.items, events: model.events, from: today, days: 7, now: model.now)
        return VStack(spacing: 6) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(week) { d in
                    VStack(spacing: 3) {
                        Text(Fmt.weekday(d.day)).font(Theme.mono(9)).foregroundStyle(Theme.meta)
                        Text(d.day.formatted(.dateTime.day())).font(Theme.mono(10, .bold))
                        ZStack(alignment: .bottom) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule().fill(Theme.accent.opacity(0.8)).frame(height: max(3, 34 * MonthLoad.fraction(d.minutes)))
                        }.frame(width: 8, height: 34)
                        ForEach(d.keyItems.prefix(1)) { Text("◆").font(.system(size: 9)).foregroundStyle(runwayColor($0.id)) }
                        HStack(spacing: 2) {
                            ForEach(0..<min(3, d.items.filter { $0.kind == .task && $0.prepParentId == nil }.count), id: \.self) { _ in
                                Circle().fill(Theme.accent).frame(width: 3, height: 3)
                            }
                        }.frame(height: 4)
                    }.frame(maxWidth: .infinity)
                }
            }
            VStack(spacing: 1) {
                ForEach(0..<Runways.lanes, id: \.self) { slot in
                    HStack(spacing: 4) {
                        ForEach(week) { d in
                            if let r = rw.runways.first(where: { $0.colorSlot == slot && $0.covers(d.day) }) {
                                Rectangle().fill(Theme.runway[slot]).opacity(r.opacity(on: d.day))
                            } else { Color.clear }
                        }
                    }.frame(height: 3)
                }
            }
        }
        .padding(10).card(12)
    }

    private func runwayColor(_ id: Int64?) -> Color {
        rw.runways.first { $0.id == id }.map { Theme.runway[$0.colorSlot] } ?? Theme.meta
    }

    // Quick questions: nothing's lost from the old step flow, they just sit on page 1 and only show when there's something to ask.

    @ViewBuilder private var weighCard: some View {
        if !model.toWeigh.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.toWeigh.count == 1 ? "Is “\(model.toWeigh[0].title)” a big deal?" : lines.weigh).font(.system(size: 13))
                ForEach(model.toWeigh) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        row("diamond", e.title, e.isAllDay ? Fmt.weekday(e.start) : "\(Fmt.weekday(e.start)) \(Fmt.time(e.start))")
                        HStack(spacing: 6) {
                            ForEach(Array(["Light", "Normal", "Big", "Huge"].enumerated()), id: \.offset) { w, name in
                                Button(name) { model.onWeighEvent(e, w) }
                                    .buttonStyle(CosmoButtonStyle(height: 26, fontSize: 11, fill: true))
                            }
                        }
                    }
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).card(12)
        }
    }

    @ViewBuilder private var sortCard: some View {
        if !model.toSort.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(lines.sort).font(.system(size: 13))
                ForEach(model.toSort) { e in
                    VStack(alignment: .leading, spacing: 6) {
                        row("calendar", e.title, e.isAllDay ? Fmt.weekday(e.start) : "\(Fmt.weekday(e.start)) \(Fmt.time(e.start))")
                        HStack(spacing: 6) {
                            Button("Task") { model.onSortEvent(e, .task) }.buttonStyle(CosmoButtonStyle(height: 26, fontSize: 11, fill: true))
                            Button("Deadline") { model.onSortEvent(e, .deadline) }.buttonStyle(CosmoButtonStyle(height: 26, fontSize: 11, fill: true))
                            Button("Just an event") { model.onSortEvent(e, .event) }
                                .buttonStyle(CosmoButtonStyle(kind: .plain, height: 26, fontSize: 11, fill: true))
                        }
                    }
                }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).card(12)
        }
    }

    @ViewBuilder private var bigCard: some View {
        if facts.askBig {
            VStack(alignment: .leading, spacing: 6) {
                Text(lines.big).font(.system(size: 13))
                ForEach(added, id: \.self) { row("checkmark", $0, "added", tint: Theme.green) }
                TextField("", text: $draft, prompt: Text("SAT Dec 5, huge, weak at math").foregroundStyle(Theme.dim))
                    .textFieldStyle(.plain).font(.system(size: 13)).tint(Theme.accent)
                    .padding(.horizontal, 12).frame(height: 32).card(10)
                    .onSubmit {
                        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty else { return }
                        model.onAddText(text)
                        added.append(text)
                        draft = ""
                    }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).card(12)
        }
    }

    // MARK: Page 2 · Lock in on

    private var lockIn: some View {
        let g = model.groups
        let today = Calendar.current.startOfDay(for: model.now)
        let day = LoadCalculator.week(model.items, events: model.events, from: today, days: 1, now: model.now)[0]
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Today").font(.system(size: 18, weight: .bold))
                Spacer()
                Text("\(Fmt.duration(facts.workMin)) planned · \(Fmt.duration(facts.freeMin)) free").font(Theme.mono(11)).foregroundStyle(Theme.meta)
            }
            VStack(spacing: 4) {
                ForEach(day.events.filter { !$0.isAllDay }.sorted { $0.start < $1.start }, id: \.id) { e in
                    row("circle", e.title, Fmt.time(e.start)).opacity(0.75)
                }
                ForEach(day.items.filter { $0.kind != .habit }) { i in
                    row(i.prepParentId != nil ? "diamond" : "circle.fill", i.title, Fmt.estimate(i.estimateMin),
                        tint: i.prepParentId != nil ? runwayColor(i.prepParentId) : Theme.accent)
                }
                if day.events.isEmpty && day.items.isEmpty { Text("Nothing planned").font(.system(size: 12)).foregroundStyle(Theme.meta) }
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).card(12)
            section("FOCUS ON · pick 1–3")
            VStack(spacing: 4) {
                ForEach(Array((g.focus + g.tasks).filter { $0.completedAt == nil }.prefix(5))) { i in
                    Button { toggleFocus(i) } label: {
                        row(i.isFocus ? "scope" : "circle", i.title, Fmt.estimate(i.estimateMin), tint: i.isFocus ? Theme.amber : Theme.dim)
                            .padding(.horizontal, 8).frame(height: 30)
                            .background(i.isFocus ? Theme.amber.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(alignment: .top, spacing: 8) {
                if facts.streakDays > 0 { FlameView(days: facts.streakDays, size: 16) }
                Text(facts.streakDays > 0 ? "\(facts.streakDays)-day streak. \(lines.lockIn)" : lines.lockIn)
                    .font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10).frame(maxWidth: .infinity, alignment: .leading).card(12)
        }
    }

    private func row(_ icon: String, _ title: String, _ trail: String, tint: Color = Theme.dim) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint).frame(width: 16)
            Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            Text(trail).font(Theme.mono(11)).foregroundStyle(Theme.meta)
        }
    }

    private func toggleFocus(_ item: Item) {
        var i = item
        i.isFocus.toggle()
        try? model.store.save(i)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        page = model.checkInStep == .lockIn ? 1 : 0
        let now = Date.now, cal = Calendar.current
        let day0 = cal.startOfDay(for: now)
        let y0 = cal.date(byAdding: .day, value: -1, to: day0)!
        let recent = (try? model.store.segments(from: cal.date(byAdding: .day, value: -14, to: day0)!, to: now)) ?? []
        facts = CheckInBrief.facts(items: model.items, events: model.events,
                                   yesterday: recent.filter { $0.start >= y0 && $0.start < day0 },
                                   checks: model.checks, weighCount: model.toWeigh.count, sortCount: model.toSort.count,
                                   focusWindow: StatsQueries.bestFocusWindow(recent, now: now), now: now)

        let key = "checkIn3.\(Store.dayKey(now))"   // v3: plan = the top two talking points
        if let json = (try? model.store.setting(key)) ?? nil,
           let cached = try? JSONDecoder().decode(CheckInBrief.Lines.self, from: Data(json.utf8)) {
            lines = cached
            return
        }
        lines = CheckInBrief.template(facts)
        guard LocalModel.isDownloaded else { return }
        let f = facts, store = model.store
        Task {
            guard let phrased = await CheckInBrief.phrase(f, generate: { system, prompt in
                try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: false, maxTokens: 400)
            }) else { return }
            if let data = try? JSONEncoder().encode(phrased) { try? store.setSetting(key, String(decoding: data, as: UTF8.self)) }
            if Date.now.timeIntervalSince(now) <= 6 { lines = phrased }      // later than that, don't swap words mid-read
        }
    }
}
