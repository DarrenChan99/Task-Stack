import CosmoCore
import SwiftUI

enum CheckInStep: Int, CaseIterable { case greeting, today, prep, sort, focus }

/// The daily check-in, an overlay inside the panel like Settings: the mascot talks one line per step.
/// Lines come from the template at once; the model's lines swap in if they arrive within 6s (and are cached for the day).
/// MVP UI; visuals and motion come later.
struct CheckInView: View {
    @Bindable var model: AppModel
    @State private var facts = CheckInBrief.Facts()
    @State private var lines = CheckInBrief.template(.init())
    @State private var prepIds: [Int64] = []
    @State private var kept: Set<Int64> = []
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
                if step == .focus {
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
        case .greeting: lines.greeting
        case .today: lines.today
        case .prep: lines.prep
        case .sort: lines.sort
        case .focus: lines.focus
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .greeting:
            EmptyView()
        case .today:
            VStack(alignment: .leading, spacing: 6) {
                ForEach(facts.top) { i in row(i.isFocus ? "scope" : "circle", i.title, Fmt.estimate(i.estimateMin)) }
                if facts.top.isEmpty { Text("Nothing urgent on the list.").font(.system(size: 12)).foregroundStyle(Theme.meta) }
            }
        case .prep:
            VStack(spacing: 6) {
                ForEach(model.items.filter { prepIds.contains($0.id ?? -1) }) { i in
                    HStack(spacing: 8) {
                        row("sparkles", i.title, i.dueAt.map { Fmt.weekday($0) } ?? "")
                        if kept.contains(i.id!) {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.green)
                        } else {
                            Button("Keep") { kept.insert(i.id!) }.buttonStyle(CosmoButtonStyle(height: 26, fontSize: 11))
                            Button("Remove") { try? model.store.softDelete([i.id!], at: .now) }
                                .buttonStyle(CosmoButtonStyle(kind: .plain, height: 26, fontSize: 11))
                        }
                    }
                }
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
        case .focus:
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
        let lastAt = UserDefaults.standard.double(forKey: "lastCheckInAt")
        let since = max(Date(timeIntervalSince1970: lastAt), now.addingTimeInterval(-36 * 3600))
        prepIds = model.items.filter { $0.prepParentId != nil && $0.completedAt == nil && $0.createdAt > since }.compactMap(\.id)
        let y0 = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: now))!
        facts = CheckInBrief.facts(items: model.items, events: model.events,
                                   yesterday: (try? model.store.segments(from: y0, to: cal.startOfDay(for: now))) ?? [],
                                   checks: model.checks, prepCount: prepIds.count, sortCount: model.toSort.count, now: now)
        steps = CheckInStep.allCases.filter { s in
            (s != .prep || !prepIds.isEmpty) && (s != .sort || !model.toSort.isEmpty) || s == model.checkInStep
        }
        if !steps.contains(model.checkInStep) { model.checkInStep = .greeting }

        let key = "checkIn.\(Store.dayKey(now))"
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
