import Foundation
import FoundationModels

/// On-device capture parser (Apple Foundation Models). The model splits and labels; dates stay with RuleParser,
/// because small models are bad at date math. The OS owns the weights, so Cosmo holds nothing between calls.
public enum CaptureLLM {
    public enum Kind: String, Sendable, CaseIterable, Codable { case task, habit, reminder, event, deadline }
    public typealias Generator = @Sendable (String) async throws -> [Item]

    public struct Item: Equatable, Sendable, Codable {
        public var kind: Kind
        public var title: String
        public var whenPhrase: String
        public var estimateMin: Int
        public var isFocus: Bool
        /// 0 none … 3 huge, only from what the user said ("this is huge"). Qwen path only.
        public var weight: Int
        /// The user's own words about it ("weak at math"), else "".
        public var context: String

        public init(kind: Kind, title: String, whenPhrase: String, estimateMin: Int, isFocus: Bool, weight: Int = 0, context: String = "") {
            self.weight = weight
            self.context = context
            self.kind = kind
            self.title = title
            self.whenPhrase = whenPhrase
            self.estimateMin = estimateMin
            self.isFocus = isFocus
        }

        /// Lenient for the Qwen path: only title is required; unknown kinds become tasks.
        public init(from decoder: any Decoder) throws {
            enum K: String, CodingKey { case kind, title, whenPhrase, estimateMin, isFocus, weight, context }
            let c = try decoder.container(keyedBy: K.self)
            kind = (try? c.decode(Kind.self, forKey: .kind)) ?? .task
            title = try c.decode(String.self, forKey: .title)
            whenPhrase = (try? c.decodeIfPresent(String.self, forKey: .whenPhrase)) ?? ""
            estimateMin = (try? c.decodeIfPresent(Int.self, forKey: .estimateMin)) ?? 0
            isFocus = (try? c.decodeIfPresent(Bool.self, forKey: .isFocus)) ?? false
            weight = min(max((try? c.decodeIfPresent(Int.self, forKey: .weight)) ?? 0, 0), 3)
            context = (try? c.decodeIfPresent(String.self, forKey: .context)) ?? ""
        }
    }

    /// Built by hand rather than with @Generable: the CommandLineTools toolchain ships no FoundationModels macro plugin.
    /// ponytail: switch Item to @Generable/@Guide once full Xcode 26 is installed.
    static var schema: GenerationSchema {
        let item = DynamicGenerationSchema(name: "Item", properties: [
            .init(name: "kind", description: "deadline = a test, exam, quiz or due date the user sits or hands in on a day; task = something to do; habit = repeats (every day, daily, every monday, every night); reminder = 'remind me' or a quick nudge at a time; event = happens at a set time with other people or at a place (meeting, call, appointment, class, lunch, dentist)",
                  schema: .init(name: "Kind", anyOf: Kind.allCases.map(\.rawValue))),
            .init(name: "title", description: "Short title, 1–6 words, without any date, time, duration or repeat words",
                  schema: .init(type: String.self)),
            .init(name: "whenPhrase", description: "The date, time or repeat words exactly as said, e.g. 'friday 3pm', 'by thursday', 'every day at 7', 'in 30 minutes'. Empty if none",
                  schema: .init(type: String.self)),
            .init(name: "estimateMin", description: "Minutes it takes if the user said so (an hour = 60), else 0", schema: .init(type: Int.self)),
            .init(name: "isFocus", description: "true only if the user said it's urgent, important or a focus item", schema: .init(type: Bool.self)),
        ])
        let root = DynamicGenerationSchema(name: "Parsed", properties: [
            .init(name: "items", description: "One entry per separate thing the user wants to do or remember, in the order said",
                  schema: .init(arrayOf: item, minimumElements: 1, maximumElements: 8)),
        ])
        return try! GenerationSchema(root: root, dependencies: [])
    }

    static let instructions = """
        You turn one dictated note into a list of to-do items for a task app. Split the note into separate items \
        wherever the user lists several things ("and", "also", commas, semicolons), but keep one thing together \
        ("salt and pepper" is one item). Never invent items. Copy date and time words into whenPhrase exactly as said.

        Example: "dentist friday 3pm and finish essay by thursday, also gym every day at 7"
        → event "Dentist" whenPhrase "friday 3pm"; task "Finish essay" whenPhrase "by thursday"; habit "Gym" whenPhrase "every day at 7".
        Example: "remind me to call mom at 6pm" → reminder "Call mom" whenPhrase "6pm".
        Example: "take out the trash tonight and remind me to water the plants tomorrow morning"
        → task "Take out the trash" whenPhrase "tonight"; reminder "Water the plants" whenPhrase "tomorrow morning". \
        Anything after "remind me" is a reminder, even in the middle of a list.
        Example: "ship the onboarding fix, it's urgent, about two hours" → task "Ship onboarding fix" estimateMin 120 isFocus true.
        """

    public static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    public static var status: String {
        switch SystemLanguageModel.default.availability {
        case .available: "Available"
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence is off"
        case .unavailable(.deviceNotEligible): "Not supported on this Mac"
        case .unavailable(.modelNotReady): "Downloading"
        case .unavailable: "Unavailable"
        }
    }

    struct Unavailable: Error {}

    /// Measured on an M-series Mac: ~2.6s per capture once loaded, ~5–7s when the OS has to load the model.
    public static let timeout: Double = 3.5

    /// Call when the pill opens: a generator bound to a session that loads while the user is still talking.
    public static func warmed() -> (@Sendable (String) async throws -> [Item])? {
        guard let session = warm() else { return nil }
        return { raw in try await generate(raw, session: session) }
    }

    static func warm() -> LanguageModelSession? {
        guard isAvailable else { return nil }
        let session = LanguageModelSession(instructions: instructions)
        session.prewarm()
        return session
    }

    /// One model call, on a fresh (ideally pre-warmed) session per capture so transcripts don't pile up.
    public static func generate(_ raw: String, session: LanguageModelSession? = nil) async throws -> [Item] {
        guard let session = session ?? warm() else { throw Unavailable() }
        let response = try await session.respond(to: raw, schema: schema, options: GenerationOptions(sampling: .greedy))
        return try response.content.value([GeneratedContent].self, forProperty: "items").map { c in
            Item(kind: Kind(rawValue: try c.value(String.self, forProperty: "kind")) ?? .task,
                 title: try c.value(String.self, forProperty: "title"),
                 whenPhrase: try c.value(String.self, forProperty: "whenPhrase"),
                 estimateMin: try c.value(Int.self, forProperty: "estimateMin"),
                 isFocus: try c.value(Bool.self, forProperty: "isFocus"))
        }
    }

    // MARK: Qwen (local MLX) path

    static let qwenSystem = instructions + """

        Reply with JSON only, no prose: {"items":[{"kind":"task|habit|reminder|event|deadline","title":"...","whenPhrase":"...","estimateMin":0,"isFocus":false,"weight":0,"context":""}]}
        kind: task = something to do; habit = repeats; reminder = "remind me" or a nudge at a time; \
        event = set time with people or at a place (meeting, call, appointment, class, lunch, dentist); \
        deadline = a test, exam, quiz, SAT/ACT or application deadline they sit or face on a day. \
        Work they do before a due date ("submit the form by friday", "finish essay by thursday") is a task.
        weight: how much the user said it matters: 0 not said; 1 normal; 2 big or important; 3 huge. \
        context: their own words about how they feel or where they're weak ("weak at math"), else "".
        Example: "SAT Dec 5, this is huge, I'm weak at math" → deadline "SAT" whenPhrase "Dec 5" weight 3 context "weak at math".
        title: 1–6 words, no date/time/duration/repeat words. whenPhrase: date/time/repeat words exactly as said, else "".
        estimateMin: minutes only if the user said so (an hour = 60), else 0. isFocus: true only if urgent/important.
        """

    struct Parsed: Decodable { var items: [Item] }

    /// Thinking off, greedy, capped: capture is latency-bound. Dates still come from RuleParser in `map`.
    public static func qwenGenerate(_ raw: String) async throws -> [Item] {
        try await ModelJSON.decode(Parsed.self) {
            try await LocalModel.shared.generate(system: qwenSystem, prompt: raw, thinking: false, maxTokens: 400, priority: true)
        }.items
    }

    /// Qwen measured warm on M-series 16GB; see ledger (Phase 0). Cold loads fall through to FM.
    public static let qwenTimeout: Double = 6   // Phase 0: warm ≈3.45s (debug), load ≈2.7s overlaps dictation via prewarm

    // MARK: chain

    /// Model result within `timeout`, else the rule parse. Never throws: capture must always save something.
    public static func parse(_ raw: String, now: Date = .now, timeout: Double = CaptureLLM.timeout,
                             generate: @escaping Generator = { try await CaptureLLM.generate($0) }) async -> [ParsedCapture] {
        await parse(raw, now: now, chain: [(generate, timeout)])
    }

    /// Each (generator, timeout) in order; the first non-empty result wins, else RuleParser.parseMany.
    public static func parse(_ raw: String, now: Date = .now, chain: [(Generator, Double)],
                             onUse: @Sendable (Int) -> Void = { _ in }) async -> [ParsedCapture] {
        for (i, (generate, timeout)) in chain.enumerated() {
            if let items = await run(raw, generate, timeout), !items.isEmpty {
                onUse(i)
                return map(items, raw: raw, now: now)
            }
        }
        return RuleParser.parseMany(raw, now: now)
    }

    /// First of result or timeout. The loser is cancelled but never awaited: a model stuck loading can't hold the capture.
    static func run(_ raw: String, _ generate: @escaping Generator, _ timeout: Double) async -> [Item]? {
        let (first, yield) = AsyncStream.makeStream(of: [Item]?.self)
        let work = Task { yield.yield(try? await generate(raw)) }
        let timer = Task { try? await Task.sleep(for: .seconds(timeout)); yield.yield(nil) }
        var it = first.makeAsyncIterator()
        let result = await it.next() ?? nil
        work.cancel()
        timer.cancel()
        yield.finish()
        return result
    }

    /// Model labels + RuleParser dates.
    public static func map(_ items: [Item], raw: String, now: Date, calendar: Calendar = .current) -> [ParsedCapture] {
        items.map { i in
            var p = RuleParser.parse(i.whenPhrase.isEmpty ? i.title : "\(i.title) \(i.whenPhrase)", now: now, calendar: calendar)
            // A timed meeting/call/place, or a dated quiz, the model filed as a task is still an event/deadline (RuleParser).
            if !(i.kind == .task && (p.kind == .event || p.kind == .deadline)) { p.kind = ItemKind(rawValue: i.kind.rawValue)! }
            let title = RuleParser.title(from: i.title)
            if !title.isEmpty { p.title = title }
            p.notes = raw
            if p.kind == .habit {
                p.dueAt = nil
                p.habitRule = p.habitRule ?? HabitRule(weekdays: Set(1...7)).string
            } else {
                p.habitRule = nil
            }
            p.estimateMin = i.estimateMin > 0 ? i.estimateMin
                : p.kind == .reminder || p.kind == .deadline ? 0 : p.kind == .event ? RuleParser.defaultEventMinutes : RuleParser.defaultTaskEstimate
            p.estimateSource = i.estimateMin > 0 ? .user : .default
            p.weight = max(i.weight, p.weight, p.kind == .deadline ? 1 : 0)
            if !i.context.isEmpty { p.context = String(i.context.prefix(120)) }
            p.isFocus = p.kind != .deadline && (i.isFocus || (p.estimateMin >= 60 && p.kind != .event))
            return p
        }
    }
}
