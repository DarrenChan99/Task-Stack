import Foundation
import GRDB

/// Learns how far off Cosmo's guesses are from the user's own edits (`estimate_edit`, written by `Store.edit`).
public enum EstimateLearner {
    /// Median of new/old over the last 20 edits of one kind of guess (the model's, or the default), clamped to 0.5…3; 1 with fewer
    /// than 3. Separate per source: the model already sees the examples, the fixed default doesn't.
    /// `category` is the item kind for now. ponytail: one ratio per kind; per-subject factors once items carry a subject.
    public static func factor(_ store: Store, category: String = ItemKind.task.rawValue, source: EstimateSource = .ai) -> Double {
        let ratios = ((try? store.db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT oldMin, newMin FROM estimate_edit
                WHERE category = ? AND oldSource = ? AND oldMin > 0
                ORDER BY at DESC, id DESC LIMIT 20
                """, arguments: [category, source.rawValue])
        }) ?? []).map { Double($0["newMin"] as Int) / Double($0["oldMin"] as Int) }.sorted()
        guard ratios.count >= 3 else { return 1 }
        let n = ratios.count
        let median = n % 2 == 1 ? ratios[n / 2] : (ratios[n / 2 - 1] + ratios[n / 2]) / 2
        return min(max(median, 0.5), 3)
    }

    /// Recent corrections for an estimate prompt: "“Physics lab report”: guessed 30m, the user said 60m".
    public static func examples(_ store: Store, n: Int = 5) -> [String] {
        ((try? store.db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT i.title, e.oldMin, e.newMin FROM estimate_edit e JOIN item i ON i.id = e.itemId
                WHERE e.oldSource IN ('ai', 'default') ORDER BY e.at DESC, e.id DESC LIMIT ?
                """, arguments: [n])
        }) ?? []).map { "“\($0["title"] as String)”: guessed \($0["oldMin"] as Int)m, the user said \($0["newMin"] as Int)m" }
    }

    /// A model or default guess, scaled by what the edits say. 5…240 like every estimate.
    public static func scaled(_ minutes: Int, factor: Double) -> Int {
        min(max(Int((Double(minutes) * factor).rounded()), 5), 240)
    }
}
