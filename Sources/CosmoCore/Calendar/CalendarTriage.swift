import Foundation
import GRDB

/// What a calendar event means to Cosmo. deadline/task → imported as an Item; event → load context only; ask → the user sorts it.
public enum CalendarKind: String, Codable, Sendable, CaseIterable, DatabaseValueConvertible { case deadline, task, event, ask }

/// One answer per normalized title, so a series (and "Essay 2 due", "Essay 3 due") shares it.
public struct CalendarVerdict: Codable, Sendable, Equatable, FetchableRecord, PersistableRecord {
    public enum Source: String, Codable, Sendable, DatabaseValueConvertible { case user, model }
    public var key: String
    public var verdict: CalendarKind
    public var source: Source
    public var confidence: Double
    public var updatedAt: Date

    public init(key: String, verdict: CalendarKind, source: Source, confidence: Double = 1, updatedAt: Date = .now) {
        self.key = key
        self.verdict = verdict
        self.source = source
        self.confidence = confidence
        self.updatedAt = updatedAt
    }

    public static let databaseTableName = "calendarVerdict"
}

extension Store {
    public func calendarVerdicts() throws -> [String: CalendarVerdict] {
        try db.read { Dictionary(uniqueKeysWithValues: try CalendarVerdict.fetchAll($0).map { ($0.key, $0) }) }
    }

    public func setCalendarVerdict(_ v: CalendarVerdict) throws { try db.write { try v.save($0) } }

    /// Event ids Cosmo itself put on the calendar (captured events): always plain events.
    func capturedEventIds() throws -> Set<String> {
        try db.read { Set(try String.fetchAll($0, sql: "SELECT eventId FROM captureLog WHERE eventId IS NOT NULL")) }
    }
}

/// Calendar event → deadline/task/event/ask. Order: user verdict → cached model verdict → rules → queue for one batched
/// model call (`AgentJob.calendar`). Same shape as `Classifier`.
public final class CalendarTriage: @unchecked Sendable {
    public static let threshold = 0.7
    public static let maxBatch = 20

    private static let dateWords: Set<String> = [
        "jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec",
        "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december",
        "mon", "tue", "tues", "wed", "thu", "thurs", "fri", "sat", "sun",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "st", "nd", "rd", "th",
    ]

    /// Lowercased, digits and date words stripped, punctuation collapsed: "Essay #2 due Nov 3" → "essay due".
    public static func key(_ title: String) -> String {
        title.lowercased()
            .split { !$0.isLetter }
            .filter { !dateWords.contains(String($0)) }
            .joined(separator: " ")
    }

    private static let deadlineWords = ["due", "deadline", "submit", "exam", "apply", "application", "pay", "renew", "turn in",
                                        "test", "quiz", "midterm", "final", "finals", "leq"]

    /// "Driving Test", "APUSH Quiz: Ch 19", "Final: APUSH", "RSI DEADLINE": a thing you sit or hand in.
    public static func isDeadlineTitle(_ title: String) -> Bool {
        let words = Set(title.lowercased().split { !$0.isLetter }.map(String.init))
        return deadlineWords.contains { $0.contains(" ") ? title.lowercased().contains($0) : words.contains($0) }
    }

    /// Cheap, certain cases only; anything else goes to the cache or the model.
    public static func rule(_ e: CalendarEvent) -> CalendarKind? {
        let cal = e.calendarTitle.lowercased()
        if e.calendarType == "birthday" || e.calendarType == "subscription" || cal.contains("holiday") || cal.contains("birthday") {
            return .event
        }
        if e.attendees > 0 || e.hasURL { return .event }
        let t = " \(e.title.lowercased()) "
        if e.isAllDay || e.end <= e.start, deadlineWords.contains(where: { t.contains(" \($0) ") || t.contains(" \($0):") }) {
            return .deadline
        }
        return nil
    }

    private let lock = NSLock()
    private var queue: [String: CalendarEvent] = [:]    // key → a sample event, for the model
    private var asked: Set<String> = []

    public init() {}

    /// Verdict for `e`, or nil (queued for the model) when nothing knows it yet.
    public func verdict(_ e: CalendarEvent, cache: [String: CalendarVerdict], enqueue: Bool = true) -> CalendarKind? {
        let k = Self.key(e.title)
        if let c = cache[k] { return c.verdict }     // user answers and model answers; rules never reach the cache
        if let r = Self.rule(e) { return r }
        guard enqueue, !k.isEmpty else { return nil }
        lock.withLock {
            if asked.insert(k).inserted { queue[k] = e }
        }
        return nil
    }

    public var pending: [String: CalendarEvent] { lock.withLock { queue } }

    private func drain() -> [String: CalendarEvent] {
        lock.withLock {
            var out: [String: CalendarEvent] = [:]
            for k in queue.keys.sorted().prefix(Self.maxBatch) { out[k] = queue.removeValue(forKey: k) }
            return out
        }
    }

    private func requeue(_ batch: [String: CalendarEvent]) { lock.withLock { queue.merge(batch) { a, _ in a } } }

    // MARK: import

    public struct Sorted: Equatable, Sendable {
        /// Events kept as calendar context (Week, Month, load).
        public var context: [CalendarEvent] = []
        /// Events waiting for the user (one per key).
        public var ask: [CalendarEvent] = []
        public var imported = 0
    }

    /// Classify every event; upsert deadlines/tasks (today onward) as task Items keyed by `calendarEventId`.
    /// A moved event moves its Item; a deleted event leaves the Item alone (it's yours now).
    /// ponytail: never auto-deletes; add sync-delete if stale calendar items pile up.
    /// `modelReady == false` sends unknowns straight to `ask`, since no model will answer them.
    public func sort(_ events: [CalendarEvent], store: Store, modelReady: Bool, now: Date = .now,
                     calendar: Calendar = .current) throws -> Sorted {
        let cache = try store.calendarVerdicts()
        let captured = try store.capturedEventIds()
        let today = calendar.startOfDay(for: now)
        var out = Sorted()
        var askKeys: Set<String> = []
        var imports: [(CalendarEvent, CalendarKind)] = []
        for e in events {
            let v = captured.contains(e.id) || captured.contains(e.id.split(separator: "@").first.map(String.init) ?? "")
                ? .event : verdict(e, cache: cache, enqueue: modelReady)
            switch v {
            case .deadline?, .task?: if e.end >= today { imports.append((e, v!)) }
            case .event?: out.context.append(e)
            case nil where modelReady: out.context.append(e)        // the model answers soon
            case .ask?, nil:
                out.context.append(e)
                if e.end >= today, askKeys.insert(Self.key(e.title)).inserted { out.ask.append(e) }
            }
        }
        guard !imports.isEmpty else { return out }
        try store.db.write { db in
            let ids = imports.map(\.0.id)
            let existing = Dictionary(try Item.filter(ids.contains(Column("calendarEventId"))).fetchAll(db)
                .map { ($0.calendarEventId!, $0) }, uniquingKeysWith: { a, _ in a })
            for (e, kind) in imports {
                let due = kind == .task ? e.start : (e.isAllDay ? e.end.addingTimeInterval(-60) : e.end)
                if var item = existing[e.id] {
                    guard item.completedAt == nil, item.deletedAt == nil, item.dueAt != due else { continue }
                    item.dueAt = due
                    try item.update(db)
                } else {
                    let minutes = Int(e.end.timeIntervalSince(e.start) / 60)
                    var item = Item(kind: .task, title: e.title,
                                    estimateMin: kind == .task && !e.isAllDay && minutes > 0 ? min(max(minutes, 15), 240)
                                        : RuleParser.defaultTaskEstimate,
                                    dueAt: due, createdAt: now)
                    item.calendarEventId = e.id
                    try item.insert(db)
                    out.imported += 1
                }
            }
        }
        return out
    }

    // MARK: batch (AgentJob.calendar)

    struct Answer: Decodable { var key: String; var verdict: CalendarKind; var confidence: Double? }
    struct Answers: Decodable { var results: [Answer] }

    static let system = """
        You sort someone's calendar entries like a personal assistant would. For each entry decide:
        deadline = something due or ending at that time (assignment, bill, application, exam date);
        task = a block they put on the calendar to do work themselves (study, write, finish, practice for);
        event = something they attend or that just happens (meeting, class, appointment, social plan, trip, sport, holiday);
        ask = genuinely unclear.
        Reply with JSON only: {"results":[{"key":"...","verdict":"deadline|task|event|ask","confidence":0.0}]}
        One result per input key, same keys. confidence is 0 to 1.
        """

    static func describe(_ e: CalendarEvent) -> String {
        let minutes = Int(e.end.timeIntervalSince(e.start) / 60)
        let length = e.isAllDay ? "all-day" : minutes <= 0 ? "no length" : "\(minutes) min"
        return "title: \(e.title.prefix(80)) | \(length)\(e.calendarTitle.isEmpty ? "" : " | calendar: \(e.calendarTitle)")"
    }

    /// One model call for up to `maxBatch` queued keys. Under `threshold` is stored as `ask`. A failed batch requeues.
    @discardableResult
    public func runBatch(store: Store, now: Date = .now,
                         generate: @Sendable (String, String) async throws -> String) async throws -> Int {
        let batch = drain()
        guard !batch.isEmpty else { return 0 }
        let prompt = batch.sorted { $0.key < $1.key }.map { "- key: \($0.key) | \(Self.describe($0.value))" }.joined(separator: "\n")
        let answers: Answers
        do {
            answers = try await ModelJSON.decode(Answers.self) { try await generate(Self.system, prompt) }
        } catch {
            requeue(batch)
            throw error
        }
        var n = 0
        for a in answers.results where batch[a.key] != nil {
            let conf = a.confidence ?? 0
            try store.setCalendarVerdict(CalendarVerdict(key: a.key, verdict: conf < Self.threshold ? .ask : a.verdict,
                                                         source: .model, confidence: conf, updatedAt: now))
            n += 1
        }
        return n
    }
}
