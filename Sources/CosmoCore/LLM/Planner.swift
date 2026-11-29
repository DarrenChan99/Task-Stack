import Foundation

/// Plans today only: one prep block per Key-ish deadline, at most 3 a day. Lengths are code; the model writes 2–3 hints.
public enum Planner {
    public static let maxBlocks = 3

    public struct Block: Equatable, Sendable {
        public var parent: Item
        public var minutes: Int
        public var daysLeft: Int
    }

    public struct Report: Equatable, Sendable {
        public var created = 0
        public var errors: [String] = []
    }

    /// How far ahead a deadline starts getting prep: huge 30 days, big 14, normal 4.
    public static func horizon(_ weight: Int) -> Int { weight >= 3 ? 30 : weight == 2 ? 14 : 4 }

    /// Huge 90 (120 in the final 3 days), big 45 (60), normal 30.
    public static func blockMin(weight: Int, daysLeft: Int) -> Int {
        let last = daysLeft <= 3
        return weight >= 3 ? (last ? 120 : 90) : weight == 2 ? (last ? 60 : 45) : 30
    }

    public static func daysLeft(_ due: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
    }

    /// Open deadlines with weight ≥ 1 inside their horizon, not stopped; top 3 by weight ÷ days left (sooner wins ties).
    public static func pick(_ items: [Item], now: Date, calendar: Calendar = .current) -> [Block] {
        items.compactMap { i -> Block? in
            guard i.kind == .deadline, i.weight >= 1, i.completedAt == nil, i.deletedAt == nil, i.id != nil,
                  i.prepMin != 0, let due = i.dueAt else { return nil }
            let d = daysLeft(due, now: now, calendar: calendar)
            guard d >= 1, d <= horizon(i.weight) else { return nil }
            return Block(parent: i, minutes: i.prepMin ?? blockMin(weight: i.weight, daysLeft: d), daysLeft: d)
        }
        .sorted { a, b in
            let sa = Double(a.parent.weight) / Double(a.daysLeft), sb = Double(b.parent.weight) / Double(b.daysLeft)
            return sa != sb ? sa > sb : a.daysLeft < b.daysLeft
        }
        .prefix(maxBlocks).map { $0 }
    }

    /// Scaled down proportionally when they don't fit today's free time; 15 min floor, 5 min steps.
    public static func fit(_ blocks: [Block], freeMin: Int?) -> [Block] {
        let total = blocks.map(\.minutes).reduce(0, +)
        guard let freeMin, total > freeMin, total > 0 else { return blocks }
        let k = Double(max(freeMin, 0)) / Double(total)
        return blocks.map { b in
            var b = b
            b.minutes = max(15, Int((Double(b.minutes) * k / 5).rounded(.down)) * 5)
            return b
        }
    }

    /// Waking time left today (8am–10pm) minus one-off timed events and today's other planned work (LoadCalculator).
    public static func freeMin(items: [Item], events: [CalendarEvent], now: Date, calendar: Calendar = .current) -> Int {
        let end = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now)!
        let from = max(now, calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now)!)
        let busy = events.filter { !$0.isAllDay && !$0.isRoutine && $0.end > from && $0.start < end }
            .map { Int(min($0.end, end).timeIntervalSince(max($0.start, from)) / 60) }.reduce(0, +)
        let work = LoadCalculator.week(items.filter { $0.prepParentId == nil }, from: now, days: 1, now: now, calendar: calendar)[0].minutes
        return max(0, Int(end.timeIntervalSince(from) / 60) - busy - work)
    }

    /// "SAT prep · 6 days"
    static func title(_ parent: Item, daysLeft: Int) -> String {
        let name = parent.title.count > 28 ? parent.title.prefix(27).trimmingCharacters(in: .whitespaces) + "…" : parent.title
        return "\(name) prep · \(daysLeft == 1 ? "tomorrow" : "\(daysLeft) days")"
    }

    struct Hints: Decodable { var hints: [String] }

    static let system = """
        You are a study coach. Write 2 or 3 concrete things to do in today's prep session for one upcoming commitment. \
        Each is 2 to 7 words, an action (e.g. "Timed math section 3", "Review missed algebra", "Flashcards Ch 19"). \
        Build on what earlier sessions covered; don't repeat them. No dates, no times, no filler like "stay focused".
        Reply with JSON only: {"hints":["...","..."]}
        """

    static func prompt(_ b: Block, minutes: Int, earlier: [String]) -> String {
        let size = ["", "normal", "big", "huge"][min(max(b.parent.weight, 0), 3)]
        return "Commitment: \(b.parent.title) (\(size)), in \(b.daysLeft) day\(b.daysLeft == 1 ? "" : "s"). Today's session: \(minutes) min."
            + (b.parent.context.map { " What they said: \($0)." } ?? "")
            + (earlier.isEmpty ? " First session." : " Earlier sessions covered: \(earlier.joined(separator: "; ")).")
    }

    /// Today's blocks. Yesterday's unfinished block is replaced, a block already made today (even deleted: skip today)
    /// is left alone. `freeMin` nil = don't scale.
    public static func plan(store: Store, now: Date = .now, calendar: Calendar = .current, freeMin: Int?,
                            generate: Nightly.Generate) async -> Report {
        var report = Report()
        let today = calendar.startOfDay(for: now)
        let items = (try? store.activeItems()) ?? []
        // Any open block from an earlier day goes, picked again today or not (deadline day, stopped, out of the top 3).
        try? store.softDelete(items.filter { $0.prepParentId != nil && $0.completedAt == nil && ($0.dueAt ?? now) < today }
            .compactMap(\.id), at: now)
        for b in fit(pick(items, now: now, calendar: calendar), freeMin: freeMin) {
            let past = (try? store.prepBlocks(b.parent.id!)) ?? []
            if past.contains(where: { $0.dueAt.map { calendar.isDate($0, inSameDayAs: today) } == true }) { continue }
            let leftovers = past.filter { $0.completedAt == nil && $0.deletedAt == nil }.compactMap(\.id)
            try? store.softDelete(leftovers, at: now)
            let earlier = past.suffix(4).flatMap { $0.notes.split(separator: "\n").map(String.init) }.suffix(8).map { $0 }
            var block = Item(kind: .task, title: title(b.parent, daysLeft: b.daysLeft), estimateMin: b.minutes,
                             dueAt: calendar.date(bySettingHour: 23, minute: 59, second: 0, of: today), createdAt: now,
                             estimateSource: .ai)
            block.prepParentId = b.parent.id
            do {
                try store.insert(&block)
                report.created += 1
            } catch {
                report.errors.append("prep \(b.parent.title): \(error)")
                continue
            }
            do {
                let h = try await ModelJSON.decode(Hints.self) {
                    try await generate(system, prompt(b, minutes: b.minutes, earlier: earlier), false, 200)
                }
                let notes = h.hints.map { String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60)) }
                    .filter { !$0.isEmpty }.prefix(3).joined(separator: "\n")
                // Notes only: the block is already on Today, and the user may have skipped or started it meanwhile.
                try store.setNotes(block.id!, notes)
            } catch {
                report.errors.append("hints \(b.parent.title): \(error)")
            }
        }
        return report
    }
}
