import Foundation
import GRDB

/// The nightly agent: first wake after 3am (or "Run now"). Plans prep for big deadlines, re-estimates open tasks that
/// still carry the default estimate, writes the one-line Stats summary. Only adds or updates; never deletes.
public enum Nightly {
    public typealias Generate = @Sendable (_ system: String, _ prompt: String, _ thinking: Bool, _ maxTokens: Int) async throws -> String

    public struct Report: Equatable, Sendable {
        public var prepCreated = 0
        public var reestimated = 0
        public var summary: String?
        public var errors: [String] = []
    }

    public static func isDue(lastRunDay: String?, now: Date, calendar: Calendar = .current) -> Bool {
        calendar.component(.hour, from: now) >= 3 && lastRunDay != Store.dayKey(now, calendar: calendar)
    }

    /// Open, dated tasks 2–14 days out that are big (≥ 60m or focus) and have no prep yet.
    public static func needsPrep(_ items: [Item], now: Date) -> [Item] {
        let prepped = Set(items.compactMap(\.prepParentId))
        return items.filter { i in
            guard let id = i.id, let due = i.dueAt, i.kind == .task, i.completedAt == nil, i.deletedAt == nil,
                  i.prepParentId == nil, !prepped.contains(id) else { return false }
            let days = due.timeIntervalSince(now) / 86_400
            return days >= 1.5 && days <= 14 && (i.estimateMin >= 60 || i.isFocus)
        }
    }

    struct Prep: Decodable { var items: [PrepItem] }
    struct PrepItem: Decodable { var title: String; var whenPhrase: String; var estimateMin: Int }
    struct Estimates: Decodable { var results: [Estimate] }
    struct Estimate: Decodable { var id: Int64; var estimateMin: Int }
    struct Summary: Decodable { var summary: String }

    static let prepSystem = """
        You plan prep sessions for one upcoming deadline. Return 2 to 4 small steps that get it done before it is due, \
        spread over the days before. Reply with JSON only:
        {"items":[{"title":"1-6 words","whenPhrase":"a day word like 'tomorrow', 'monday', 'in 3 days'","estimateMin":30}]}
        Never put a step on or after the due day. Never compute dates; use day words only.
        """

    static let estimateSystem = """
        Estimate how many minutes each task takes for a busy high-school student / founder. Reply with JSON only:
        {"results":[{"id":1,"estimateMin":30}]} One result per id. Use 5 to 240.
        """

    static let summarySystem = """
        You are Cosmo, a small pixel mascot in a task app. Write one short, warm, specific line (max 14 words) \
        about yesterday from the numbers given. No emoji, no hashtags. Reply with JSON only: {"summary":"..."}
        """

    /// Day words strictly before the due day, so the model picks rather than computes ("tomorrow", "saturday", …).
    static func prepDays(now: Date, due: Date, calendar: Calendar) -> [String] {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 0
        return (1..<max(2, min(days, 7))).map { i in
            i == 1 ? "tomorrow" : calendar.date(byAdding: .day, value: i, to: now)!.formatted(.dateTime.weekday(.wide)).lowercased()
        }
    }

    public static func run(store: Store, now: Date = .now, calendar: Calendar = .current, generate: Generate) async -> Report {
        var report = Report()
        let items = (try? store.activeItems()) ?? []

        // 1. Prep: one thinking call per deadline.
        for parent in needsPrep(items, now: now) {
            let due = parent.dueAt!
            let prompt = "Deadline: \(parent.title) (\(parent.estimateMin) min of work). Today is \(now.formatted(.dateTime.weekday(.wide).month().day())). Due \(due.formatted(.dateTime.weekday(.wide).month().day())), \(Int((due.timeIntervalSince(now) / 86_400).rounded())) days from now."
                + " Pick days only from: \(prepDays(now: now, due: due, calendar: calendar).joined(separator: ", "))."
            do {
                // Thinking first; Qwen3.5-4B can think past any sane cap without answering, so the retry runs without it.
                var thinking = true
                let prep = try await ModelJSON.decode(Prep.self) {
                    defer { thinking = false }
                    return try await generate(prepSystem, prompt, thinking, thinking ? 1500 : 600)
                }
                for p in prep.items.prefix(4) where !p.title.isEmpty {
                    var date = RuleParser.parse("x \(p.whenPhrase)", now: now, calendar: calendar).dueAt
                        ?? calendar.date(byAdding: .day, value: 1, to: now)
                    if let d = date, d >= due { date = calendar.date(byAdding: .day, value: -1, to: due) }
                    var item = Item(kind: .task, title: String(p.title.prefix(60)), notes: "prep:\(parent.id!)",
                                    estimateMin: min(max(p.estimateMin, 10), 180), dueAt: date, createdAt: now)
                    item.prepParentId = parent.id
                    try store.insert(&item)
                    report.prepCreated += 1
                }
            } catch {
                report.errors.append("prep \(parent.title): \(error)")
            }
        }

        // 2. Re-estimate open tasks still on the default estimate (the user's own numbers are left alone).
        let open = items.filter { $0.kind == .task && $0.completedAt == nil && $0.prepParentId == nil
            && $0.estimateMin == RuleParser.defaultTaskEstimate && $0.id != nil }.prefix(30)
        if !open.isEmpty {
            let prompt = open.map { "\($0.id!): \($0.title)" }.joined(separator: "\n")
            do {
                let est = try await ModelJSON.decode(Estimates.self) { try await generate(estimateSystem, prompt, false, 600) }
                let byId = Dictionary(open.map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a })
                for e in est.results {
                    guard var item = byId[e.id] else { continue }
                    let m = min(max(e.estimateMin, 5), 240)
                    if m != item.estimateMin { item.estimateMin = m; try store.save(item); report.reestimated += 1 }
                }
            } catch {
                report.errors.append("estimates: \(error)")
            }
        }

        // 3. One-line Stats summary about yesterday.
        let y0 = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now))!, y1 = calendar.startOfDay(for: now)
        let doneY = items.filter { $0.completedAt.map { $0 >= y0 && $0 < y1 } == true }.count
        let segs = (try? store.segments(from: y0, to: y1)) ?? []
        let focused = Int(segs.filter { $0.verdict == .on }.map(\.seconds).reduce(0, +) / 60)
        let drifted = Int(segs.filter { $0.verdict == .off }.map(\.seconds).reduce(0, +) / 60)
        let top = Dictionary(grouping: segs, by: \.category).mapValues { $0.map(\.seconds).reduce(0, +) }.max { $0.value < $1.value }?.key
        let facts = "Yesterday: \(doneY) things done, \(focused) min focused, \(drifted) min drifted\(top.map { ", most time in \($0)" } ?? ""). Open tasks now: \(items.filter { $0.completedAt == nil && $0.kind == .task }.count)."
        do {
            let s = try await ModelJSON.decode(Summary.self) { try await generate(summarySystem, facts, false, 120) }
            let line = s.summary.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty, line.count <= 140 {
                try? store.setSetting("statsSummary", line)
                report.summary = line
            }
        } catch {
            report.errors.append("summary: \(error)")
        }
        return report
    }
}
