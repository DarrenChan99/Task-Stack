import Foundation

/// The daily check-in's words: pure facts about the day, then one line per step, from the local model or a template.
public enum CheckInBrief {
    public struct Facts: Equatable, Sendable {
        public var weekday = 2                 // Calendar weekday, 1 = Sunday
        public var hour = 9
        public var yesterdayDone = 0
        public var yesterdayFocusedMin = 0
        /// Top open tasks for today: focus, then due today, then overdue, then undated. At most 3.
        public var top: [Item] = []
        public var overdue = 0
        public var workMin = 0                 // estimates of today's open tasks
        public var meetingMin = 0              // timed events still ahead today
        public var freeMin = 0                 // waking time left today (until 10pm) minus those meetings
        public var prepCount = 0
        public var sortCount = 0
        public var streakDays = 0              // best running habit streak
        public var heavy: Bool { workMin + meetingMin > LoadCalculator.heavyMin }
        public var light: Bool { workMin + meetingMin < LoadCalculator.mediumMin }
        public init() {}
    }

    public struct Lines: Codable, Equatable, Sendable {
        public var greeting, today, prep, sort, focus: String
    }

    public static func facts(items: [Item], events: [CalendarEvent], yesterday: [ActivitySegment], checks: [String: Set<Int64>],
                             prepCount: Int, sortCount: Int, now: Date, calendar: Calendar = .current) -> Facts {
        var f = Facts()
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let y0 = calendar.date(byAdding: .day, value: -1, to: today)!
        f.weekday = calendar.component(.weekday, from: now)
        f.hour = calendar.component(.hour, from: now)
        f.yesterdayDone = items.filter { $0.completedAt.map { $0 >= y0 && $0 < today } == true }.count
            + (checks[Store.dayKey(y0, calendar: calendar)]?.count ?? 0)
        f.yesterdayFocusedMin = StatsQueries.activity(yesterday).focusedMin

        let open = items.filter { $0.kind == .task && $0.completedAt == nil && $0.deletedAt == nil }
        func rank(_ i: Item) -> Int? {
            if i.isFocus { return 0 }
            guard let d = i.dueAt else { return 3 }
            return d >= today && d < tomorrow ? 1 : d < today ? 2 : nil      // later-dated work isn't today's
        }
        let todays = open.compactMap { i in rank(i).map { (i, $0) } }
        f.top = todays.sorted { ($0.1, $0.0.dueAt ?? .distantFuture) < ($1.1, $1.0.dueAt ?? .distantFuture) }.prefix(3).map(\.0)
        f.overdue = todays.filter { $0.1 == 2 }.count
        f.workMin = todays.map(\.0.estimateMin).reduce(0, +)

        let end = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now)!
        let from = max(now, calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now)!)
        f.meetingMin = events.filter { !$0.isAllDay && !$0.isRoutine && $0.end > from && $0.start < end }
            .map { Int(min($0.end, end).timeIntervalSince(max($0.start, from)) / 60) }.reduce(0, +)
        f.freeMin = max(0, Int(end.timeIntervalSince(from) / 60) - f.meetingMin)
        f.prepCount = prepCount
        f.sortCount = sortCount
        f.streakDays = StatsQueries.streaks(items, checks: checks, now: now, calendar: calendar).map(\.days).max() ?? 0
        return f
    }

    static func hours(_ min: Int) -> String {
        min < 60 ? "\(min)m" : min % 60 < 15 || min % 60 >= 45 ? "\(Int((Double(min) / 60).rounded()))h" : "\(min / 60)½h"
    }

    /// Always available, instant. Picks by fact: weekday, yesterday, heavy/light day, overdue, streak.
    public static func template(_ f: Facts) -> Lines {
        let hi = f.hour < 12 ? "Morning!" : f.hour < 17 ? "Afternoon!" : "Evening!"
        let hello = f.weekday == 2 ? "\(hi) Fresh week." : f.weekday == 6 ? "\(hi) Last push before the weekend."
            : f.weekday == 1 || f.weekday == 7 ? "\(hi) Easy weekend pace." : hi
        let y = f.yesterdayDone > 0
            ? " Yesterday you got \(f.yesterdayDone) done\(f.yesterdayFocusedMin >= 30 ? " and focused \(hours(f.yesterdayFocusedMin))" : "")."
            : " Yesterday was quiet. Clean slate today."
        var today = f.top.isEmpty ? "Nothing on your list yet." : f.heavy ? "Big day, so let's keep it tight." : f.light ? "Light day." : "A solid day."
        today += f.meetingMin > 0 ? " \(hours(f.meetingMin)) of meetings, about \(hours(f.freeMin)) free." : " About \(hours(f.freeMin)) free."
        if f.overdue > 0 { today += " \(f.overdue) overdue, worth clearing first." }
        let prep = f.prepCount > 0 ? "I lined up \(f.prepCount) prep step\(f.prepCount == 1 ? "" : "s") overnight. Keep what helps." : "No new prep overnight."
        let sort = f.sortCount > 0 ? "\(f.sortCount) calendar thing\(f.sortCount == 1 ? "" : "s") I couldn't place. Quick sort?" : "Calendar's all sorted."
        let focus = f.streakDays >= 3 ? "\(f.streakDays)-day streak going. Pick the one thing that matters most." : "Pick the one thing that matters most."
        return Lines(greeting: hello + y, today: today, prep: prep, sort: sort, focus: focus)
    }

    static let system = """
        You are Cosmo, a small pixel mascot who is the user's personal assistant, walking them through their morning check-in. \
        Warm, brief, concrete. Use the numbers you are given. Never guilt-trip, never nag, no emoji, no exclamation overload. \
        One short line per step (max 22 words), in your own voice, talking to the user as "you".
        Reply with JSON only: {"greeting":"...","today":"...","prep":"...","sort":"...","focus":"..."}
        greeting = hello plus yesterday; today = the shape of today; prep = the prep steps you made overnight; \
        sort = calendar entries you need them to sort; focus = invite them to pick one focus.
        """

    static func prompt(_ f: Facts, calendar: Calendar = .current) -> String {
        let day = calendar.weekdaySymbols[(f.weekday - 1) % 7]
        return """
            Today is \(day), \(f.hour):00. Yesterday: \(f.yesterdayDone) things done, \(f.yesterdayFocusedMin) min focused.
            Today: \(f.top.count) top tasks (\(f.top.map(\.title).joined(separator: "; "))), \(f.workMin) min of task work, \
            \(f.overdue) overdue, \(f.meetingMin) min of meetings, \(f.freeMin) min free. \(f.heavy ? "Heavy day." : f.light ? "Light day." : "")
            Prep steps made overnight: \(f.prepCount). Calendar entries to sort: \(f.sortCount). Best habit streak: \(f.streakDays) days.
            """
    }

    /// One model call. nil on bad output; the caller keeps the template.
    public static func phrase(_ f: Facts, generate: @Sendable (String, String) async throws -> String) async -> Lines? {
        try? await ModelJSON.decode(Lines.self) { try await generate(system, prompt(f)) }
    }
}
