import Foundation
import FoundationModels

/// On-device capture parser (Apple Foundation Models). The model splits and labels; dates stay with RuleParser,
/// because small models are bad at date math. The OS owns the weights, so Cosmo holds nothing between calls.
public enum CaptureLLM {
    public enum Kind: String, Sendable, CaseIterable { case task, habit, reminder, event }

    public struct Item: Equatable, Sendable {
        public var kind: Kind
        public var title: String
        public var whenPhrase: String
        public var estimateMin: Int
        public var isFocus: Bool

        public init(kind: Kind, title: String, whenPhrase: String, estimateMin: Int, isFocus: Bool) {
            self.kind = kind
            self.title = title
            self.whenPhrase = whenPhrase
            self.estimateMin = estimateMin
            self.isFocus = isFocus
        }
    }

    /// Built by hand rather than with @Generable: the CommandLineTools toolchain ships no FoundationModels macro plugin.
    /// ponytail: switch Item to @Generable/@Guide once full Xcode 26 is installed.
    static var schema: GenerationSchema {
        let item = DynamicGenerationSchema(name: "Item", properties: [
            .init(name: "kind", description: "task = something to do; habit = repeats (every day, daily, every monday, every night); reminder = 'remind me' or a quick nudge at a time; event = happens at a set time with other people or at a place (meeting, call, appointment, class, lunch, dentist)",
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

    /// Model result within `timeout`, else the rule parse. Never throws: capture must always save something.
    public static func parse(_ raw: String, now: Date = .now, timeout: Double = CaptureLLM.timeout,
                             generate: @escaping @Sendable (String) async throws -> [Item] = { try await CaptureLLM.generate($0) }) async -> [ParsedCapture] {
        let items: [Item]? = await withTaskGroup(of: [Item]?.self) { group in
            group.addTask { try? await generate(raw) }
            group.addTask { try? await Task.sleep(for: .seconds(timeout)); return nil }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard let items, !items.isEmpty else { return RuleParser.parseMany(raw, now: now) }
        return map(items, raw: raw, now: now)
    }

    /// Model labels + RuleParser dates.
    public static func map(_ items: [Item], raw: String, now: Date, calendar: Calendar = .current) -> [ParsedCapture] {
        items.map { i in
            var p = RuleParser.parse(i.whenPhrase.isEmpty ? i.title : "\(i.title) \(i.whenPhrase)", now: now, calendar: calendar)
            // A timed meeting/call/place the model filed as a task is still an event (RuleParser's keyword check).
            if !(i.kind == .task && p.kind == .event) { p.kind = ItemKind(rawValue: i.kind.rawValue)! }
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
                : p.kind == .reminder ? 0 : p.kind == .event ? RuleParser.defaultEventMinutes : RuleParser.defaultTaskEstimate
            p.isFocus = i.isFocus || (p.estimateMin >= 60 && p.kind != .event)
            return p
        }
    }
}

extension Store {
    /// Model calls today, shown in Settings.
    public func llmCallsToday(now: Date = .now) -> Int {
        let parts = ((try? setting("llmCalls")) ?? nil)?.split(separator: "=") ?? []
        return parts.count == 2 && parts[0] == Store.dayKey(now) ? Int(parts[1]) ?? 0 : 0
    }

    public func recordLLMCall(now: Date = .now) {
        try? setSetting("llmCalls", "\(Store.dayKey(now))=\(llmCallsToday(now: now) + 1)")
    }
}
