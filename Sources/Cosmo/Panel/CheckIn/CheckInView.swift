import CosmoCore
import SwiftUI

/// Today's plan → Is this a big deal? → calendar sort → Anything big coming? (Mondays) → Lock in.
enum CheckInStep: Int, CaseIterable { case plan, weigh, sort, big, lockIn }

/// The daily check-in, an overlay inside the panel like Settings: the mascot talks one line per step.
/// Lines come from the template at once; the model's lines swap in if they arrive within 6s (and are cached for the day).
/// Steps without anything to ask (no weighs, nothing to sort, not Monday) are skipped.
struct CheckInView: View {
    @Bindable var model: AppModel
    @State private var facts = CheckInBrief.Facts()
    @State private var lines = CheckInBrief.template(.init())
    @State private var draft = ""
    @State private var added: [String] = []
    @State private var steps: [CheckInStep] = CheckInStep.allCases
    @State private var loaded = false

    private var step: CheckInStep { model.checkInStep }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                MascotView(state: .talk, scale: 3)
                Text(line).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .card(14)
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.accent.opacity(0.35)))
                    .id(step)
                    .transition(.opacity)
            }
            content
            HStack {
                Button("Skip today") { model.finishCheckIn() }.buttonStyle(CosmoButtonStyle(kind: .plain, height: 32, fontSize: 12))
                Spacer()
                HStack(spacing: 5) {
                    ForEach(steps, id: \.self) { s in
                        Circle().fill(s == step ? Theme.accent : Color.white.opacity(0.2)).frame(width: 6, height: 6)
                    }
                }
                Spacer()
                if step == .lockIn {
                    Button("Lock in now") {
                        if !model.lockedIn { model.onToggleLockIn() }
                        model.finishCheckIn()
                    }.buttonStyle(CosmoButtonStyle(height: 32, fontSize: 12))
                    Button("Let's go") { model.finishCheckIn() }.buttonStyle(CosmoButtonStyle(kind: .primary, height: 32, fontSize: 12))
                } else {
                    Button("Next") { advance() }.buttonStyle(CosmoButtonStyle(kind: .primary, height: 32, fontSize: 12))
                }
            }
        }
        .animation(.easeOut(duration: 0.2), value: step)
        .onAppear(perform: load)
    }

    private var line: String {
        switch step {
        case .plan: lines.plan
        case .weigh: model.toWeigh.count == 1 ? "Quick one: is “\(model.toWeigh[0].title)” a big deal?" : lines.weigh
        case .sort: lines.sort
        case .big: lines.big
        case .lockIn: lines.lockIn
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .plan:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(model.groups.keyComing.prefix(3)) { KeyBadge(item: $0, now: model.now) }
                ForEach(facts.top) { i in row(i.isFocus ? "scope" : "circle", i.title, Fmt.estimate(i.estimateMin)) }
            }
        case .weigh:
            VStack(spacing: 8) {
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
                    .padding(10).card(12)
                }
                if model.toWeigh.isEmpty { Text("All weighed.").font(.system(size: 12)).foregroundStyle(Theme.meta) }
            }
        case .sort:
            VStack(spacing: 8) {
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
                    .padding(10).card(12)
                }
                if model.toSort.isEmpty { Text("All sorted.").font(.system(size: 12)).foregroundStyle(Theme.meta) }
            }
        case .big:
            VStack(alignment: .leading, spacing: 6) {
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
        case .lockIn:
            let g = model.groups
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
        }
    }

    private func row(_ icon: String, _ title: String, _ trail: String, tint: Color = Theme.dim) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint).frame(width: 16)
            Text(title).font(.system(size: 13)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
            Text(trail).font(Theme.mono(11)).foregroundStyle(Theme.meta)
        }
    }

    private func advance() {
        guard let i = steps.firstIndex(of: step), i + 1 < steps.count else { return }
        model.checkInStep = steps[i + 1]
    }

    private func toggleFocus(_ item: Item) {
        var i = item
        i.isFocus.toggle()
        try? model.store.save(i)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let now = Date.now, cal = Calendar.current
        let y0 = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
        facts = CheckInBrief.facts(items: model.items, events: model.events,
                                   yesterday: (try? model.store.segments(from: y0, to: cal.startOfDay(for: now))) ?? [],
                                   checks: model.checks, weighCount: model.toWeigh.count, sortCount: model.toSort.count, now: now)
        steps = CheckInStep.allCases.filter { s in
            (s != .weigh || !model.toWeigh.isEmpty) && (s != .sort || !model.toSort.isEmpty) && (s != .big || facts.askBig)
                || s == model.checkInStep
        }
        if !steps.contains(model.checkInStep) { model.checkInStep = .plan }

        let key = "checkIn2.\(Store.dayKey(now))"   // v2: plan/weigh/sort/big/lockIn lines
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
