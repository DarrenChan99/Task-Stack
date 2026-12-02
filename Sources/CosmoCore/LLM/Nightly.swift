import Foundation
import GRDB

/// The nightly agent: first wake after 3am (or "Run now"). Plans today's prep blocks (Planner), re-estimates open tasks
/// whose estimate is still the default (scaled by the user's past corrections), writes the one-line Stats summary.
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

    struct Estimates: Decodable { var results: [Estimate] }
    struct Estimate: Decodable { var id: Int64; var estimateMin: Int }
    struct Summary: Decodable { var summary: String }

    static let estimateSystem = """
        Estimate how many minutes each task takes for a busy high-school student / founder. Reply with JSON only:
        {"results":[{"id":1,"estimateMin":30}]} One result per id. Use 5 to 240.
        """

    static let summarySystem = """
        You are Cosmo, a small pixel mascot in a task app. Write one short, warm, specific line (max 14 words) \
        about yesterday from the numbers given. No emoji, no hashtags. Reply with JSON only: {"summary":"..."}
        """

    public static func run(store: Store, now: Date = .now, calendar: Calendar = .current, freeMin: Int? = nil,
                           generate: Generate) async -> Report {
        var report = Report()
        let items = (try? store.activeItems()) ?? []

        // 1. Today's prep blocks.
        let plan = await Planner.plan(store: store, now: now, calendar: calendar, freeMin: freeMin, generate: generate)
        report.prepCreated = plan.created
        report.errors += plan.errors

        // 2. Re-estimate open tasks still on the default estimate (the user's own numbers are left alone).
        let open = items.filter { $0.kind == .task && $0.completedAt == nil && $0.prepParentId == nil
            && $0.estimateSource == .default && $0.id != nil }.prefix(30)
        if !open.isEmpty {
            let prompt = open.map { "\($0.id!): \($0.title)" }.joined(separator: "\n")
            // The user's past corrections, as examples and as a scale on the answer (EstimateLearner).
            let examples = EstimateLearner.examples(store)
            let system = examples.isEmpty ? estimateSystem
                : estimateSystem + "\nThis user's corrections of past guesses (match their pace):\n" + examples.joined(separator: "\n")
            let factor = EstimateLearner.factor(store)
            do {
                let est = try await ModelJSON.decode(Estimates.self) { try await generate(system, prompt, false, 600) }
                let byId = Dictionary(open.map { ($0.id!, $0) }, uniquingKeysWith: { a, _ in a })
                for e in est.results {
                    guard byId[e.id] != nil else { continue }
                    let m = EstimateLearner.scaled(e.estimateMin, factor: factor)
                    // Two columns only: `items` was read before the model calls, so a full save could undo a completion.
                    try store.setAIEstimate(e.id, m)
                    report.reestimated += 1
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
