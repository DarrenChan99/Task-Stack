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
    /// Item.weight for a deadline; nil = unknown (the model was unsure, or nobody said), so the check-in asks.
    public var weight: Int?

    public init(key: String, verdict: CalendarKind, source: Source, confidence: Double = 1, updatedAt: Date = .now,
                weight: Int? = nil) {
        self.key = key
        self.weight = weight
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
        "mon", "tue", "tues", "wed", "thu", "thurs", "fri", "sun",   // not "sat": the SAT
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "st", "nd", "rd", "th",
    ]

    /// Lowercased, digits and date words stripped, punctuation collapsed: "Essay #2 due Nov 3" → "essay due".
    public static func key(_ title: String) -> String {
        title.lowercased()
            .split { !$0.isLetter }
            .filter { !dateWords.contains(String($0)) }
            .joined(separator: " ")
    }

    /// Things you sit or hand in: a deadline at any length, before the attendee check (a class quiz has 30 attendees).
    private static let strongWords = ["test", "quiz", "midterm", "final", "finals", "exam", "leq", "application", "deadline"]
    /// Weaker: only a deadline when all-day or zero-length ("Pay rent" at 3pm for an hour is a work block).
    private static let weakWords = ["due", "submit", "apply", "pay", "renew", "turn in"]
    /// "Study for chem test" is work toward the test, not the test.
    private static let workWords = ["study", "studying", "prep", "review", "practice", "practise", "work", "finish", "write", "cram"]

    private static func words(_ title: String) -> Set<String> { Set(title.lowercased().split { !$0.isLetter }.map(String.init)) }

    /// "Driving Test", "APUSH Quiz: Ch 19", "Final: APUSH", "RSI DEADLINE": a thing you sit or hand in.
    public static func isDeadlineTitle(_ title: String) -> Bool {
        let w = words(title)
        // "SAT"/"PSAT" only in caps: "Soccer Sat 9am" is Saturday.
        let sat = title.split { !$0.isLetter }.contains { $0 == "SAT" || $0 == "PSAT" }
        return (sat || !w.isDisjoint(with: strongWords)) && w.isDisjoint(with: workWords)
    }

    /// Cheap, certain cases only; anything else goes to the cache or the model.
    public static func rule(_ e: CalendarEvent) -> CalendarKind? {
        let cal = e.calendarTitle.lowercased()
        if e.calendarType == "birthday" || cal.contains("holiday") || cal.contains("birthday") { return .event }
        if isDeadlineTitle(e.title) { return .deadline }
        if e.isRoutine { return .event }
        // School feeds attach a link to everything, so a link there says nothing.
        if e.calendarType != "subscription", e.attendees > 0 || e.hasURL { return .event }
        let t = " \(e.title.lowercased()) "
        if e.isAllDay || e.end <= e.start, weakWords.contains(where: { t.contains(" \($0) ") || t.contains(" \($0):") }) {
            return .deadline
        }
        return nil
    }

    private let lock = NSLock()
    private var queue: [String: CalendarEvent] = [:]    // key → a sample event, for the model
    private var asked: Set<String> = []

    public init() {}

    /// Verdict for `e`, or nil (queued for the model) when nothing knows it yet. Order: the user's answer → rules →
    /// the model's cached answer. A rule deadline with no cached answer is still queued, for its weight.
    public func verdict(_ e: CalendarEvent, cache: [String: CalendarVerdict], enqueue: Bool = true) -> CalendarKind? {
        let k = Self.key(e.title)
        if let c = cache[k], c.source == .user { return c.verdict }
        let r = Self.rule(e)
        if r == .event { return r }
        if let c = cache[k] { return r ?? c.verdict }
        if enqueue, !k.isEmpty {
            lock.withLock {
                if asked.insert(k).inserted { queue[k] = e }
            }
        }
        return r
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
        /// Deadlines whose weight nobody knows yet: "Is *Driving Test* a big deal?" (one per key).
        public var weigh: [CalendarEvent] = []
        public var imported = 0
    }

    /// Classify every event; upsert deadlines/tasks (today onward) as Items keyed by `calendarEventId`.
    /// A moved event moves its Item; a deleted event leaves the Item alone (it's yours now). An open import whose event
    /// now reads as a plain event (routine, or re-sorted) is removed.
    /// ponytail: never auto-deletes; add sync-delete if stale calendar items pile up.
    /// `modelReady == false` sends unknowns straight to `ask`, since no model will answer them.
    public func sort(_ events: [CalendarEvent], store: Store, modelReady: Bool, now: Date = .now,
                     calendar: Calendar = .current) throws -> Sorted {
        let cache = try store.calendarVerdicts()
        let captured = try store.capturedEventIds()
        let today = calendar.startOfDay(for: now)
        var out = Sorted()
        var askKeys: Set<String> = [], weighKeys: Set<String> = []
        var imports: [(CalendarEvent, CalendarKind)] = []
        var plain: [String] = []
        for e in events {
            let v = captured.contains(e.id) || captured.contains(e.id.split(separator: "@").first.map(String.init) ?? "")
                ? .event : verdict(e, cache: cache, enqueue: modelReady)
            switch v {
            case .deadline?, .task?: if e.end >= today { imports.append((e, v!)) }
            case .event?:
                out.context.append(e)
                plain.append(e.id)
            case nil where modelReady: out.context.append(e)        // the model answers soon
            case .ask?, nil:
                out.context.append(e)
                if e.end >= today, askKeys.insert(Self.key(e.title)).inserted { out.ask.append(e) }
            }
        }
        for (e, kind) in imports where kind == .deadline {
            let k = Self.key(e.title)
            if cache[k]?.weight == nil, cache[k] != nil || !modelReady, weighKeys.insert(k).inserted { out.weigh.append(e) }
        }
        try store.db.write { db in
            if !plain.isEmpty {
                // Only imports the user never touched: an edited, focused or started one stays.
                try Item.filter(plain.contains(Column("calendarEventId")) && Column("completedAt") == nil && Column("deletedAt") == nil
                                && Column("notes") == "" && Column("scheduledStart") == nil && Column("isFocus") == false)
                    .updateAll(db, Column("deletedAt").set(to: now))
            }
            guard !imports.isEmpty else { return }
            let ids = imports.map(\.0.id)
            let existing = Dictionary(try Item.filter(ids.contains(Column("calendarEventId"))).fetchAll(db)
                .map { ($0.calendarEventId!, $0) }, uniquingKeysWith: { a, _ in a })
            for (e, kind) in imports {
                let due = e.isAllDay ? e.end.addingTimeInterval(-60) : e.start
                let weight = kind == .deadline ? cache[Self.key(e.title)]?.weight ?? 1 : 0
                if var item = existing[e.id] {
                    guard item.completedAt == nil, item.deletedAt == nil else { continue }
                    let before = item
                    item.dueAt = due
                    if kind == .deadline { item.kind = .deadline; item.weight = weight }
                    if item != before { try item.update(db) }
                } else {
                    let minutes = Int(e.end.timeIntervalSince(e.start) / 60)
                    let timed = kind == .task && !e.isAllDay && minutes > 0
                    var item = Item(kind: kind == .deadline ? .deadline : .task, title: e.title,
                                    estimateMin: timed ? min(max(minutes, 15), 240) : kind == .deadline ? 0 : RuleParser.defaultTaskEstimate,
                                    dueAt: due, createdAt: now, weight: weight, estimateSource: timed ? .user : .default)
                    item.calendarEventId = e.id
                    try item.insert(db)
                    out.imported += 1
                }
            }
        }
        return out
    }

    // MARK: batch (AgentJob.calendar)

    struct Answer: Decodable { var key: String; var verdict: CalendarKind; var weight: Int?; var confidence: Double? }
    struct Answers: Decodable { var results: [Answer] }

    static let system = """
        You sort someone's calendar entries like a personal assistant would. For each entry decide:
        deadline = something due or ending at that time (assignment, bill, application, exam date);
        task = a block they put on the calendar to do work themselves (study, write, finish, practice for);
        event = something they attend or that just happens (meeting, class, appointment, social plan, trip, sport, holiday);
        ask = genuinely unclear.
        weight = how much it matters to a busy high-school student: 0 routine or no big deal (anything that repeats, \
        class, practice, lunch); 1 normal (homework due, a quiz); 2 big (unit test, driving test, important appointment, \
        competition); 3 huge (final exam, SAT/ACT, AP exam, college or program application deadline). One-off beats repeating.
        School-calendar items like "CFU", "WS" (worksheet), "HW", "Lab" are task (homework due that day); exams, tests and \
        the SAT are deadline (SAT and finals weight 3).
        Reply with JSON only: {"results":[{"key":"...","verdict":"deadline|task|event|ask","weight":0,"confidence":0.0}]}
        One result per input key, same keys. confidence (0 to 1) covers both the verdict and the weight.
        """

    static func describe(_ e: CalendarEvent) -> String {
        let minutes = Int(e.end.timeIntervalSince(e.start) / 60)
        let length = e.isAllDay ? "all-day" : minutes <= 0 ? "no length" : "\(minutes) min"
        let repeats = e.recurring ? " | repeats" : e.occurrences > 1 ? " | \(e.occurrences)× in 6 weeks" : " | one-off"
        return "title: \(e.title.prefix(80)) | \(length)\(repeats)\(e.calendarTitle.isEmpty ? "" : " | calendar: \(e.calendarTitle)")"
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
            let sure = conf >= Self.threshold
            try store.setCalendarVerdict(CalendarVerdict(key: a.key, verdict: sure ? a.verdict : .ask, source: .model,
                                                         confidence: conf, updatedAt: now,
                                                         weight: sure ? a.weight.map { min(max($0, 0), 3) } : nil))
            n += 1
        }
        return n
    }
}
