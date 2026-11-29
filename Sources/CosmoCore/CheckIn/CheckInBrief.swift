import Foundation

/// The daily check-in's words: pure facts about the day, then one line per step, from the local model or a template.
public enum CheckInBrief {
    /// A Key commitment as the brief tells it: "SAT in 6 days: 1½h of prep".
    public struct Key: Equatable, Sendable {
        public var title: String
        public var daysLeft: Int
        /// Today's open prep block for it, if the Planner made one.
        public var blockMin: Int?
        public init(title: String, daysLeft: Int, blockMin: Int?) { self.title = title; self.daysLeft = daysLeft; self.blockMin = blockMin }
    }

    public struct Facts: Equatable, Sendable {
        public var weekday = 2                 // Calendar weekday, 1 = Sunday
        public var hour = 9
        public var yesterdayDone = 0
        public var yesterdayFocusedMin = 0
        /// Key deadlines in the next two weeks, soonest first (bigger first on ties). At most 3.
        public var keys: [Key] = []
        /// Top open tasks for today (prep blocks aside): focus, then due today, then overdue, then undated. At most 3.
        public var top: [Item] = []
        public var overdue = 0
        public var workMin = 0                 // today's open work: tasks plus prep blocks
        public var meetingMin = 0              // timed one-off events still ahead today
        public var freeMin = 0                 // waking time left today (until 10pm) minus those meetings
        public var weighCount = 0              // "Is this a big deal?" asks
        public var sortCount = 0
        public var streakDays = 0              // best running habit streak
        public var askBig: Bool { weekday == 2 }
        public init() {}
    }

    public struct Lines: Codable, Equatable, Sendable {
        public var plan, weigh, sort, big, lockIn: String
    }

    public static func facts(items: [Item], events: [CalendarEvent], yesterday: [ActivitySegment], checks: [String: Set<Int64>],
                             weighCount: Int, sortCount: Int, now: Date, calendar: Calendar = .current) -> Facts {
        var f = Facts()
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!
        let y0 = calendar.date(byAdding: .day, value: -1, to: today)!
        f.weekday = calendar.component(.weekday, from: now)
        f.hour = calendar.component(.hour, from: now)
        f.yesterdayDone = items.filter { $0.completedAt.map { $0 >= y0 && $0 < today } == true }.count
            + (checks[Store.dayKey(y0, calendar: calendar)]?.count ?? 0)
        f.yesterdayFocusedMin = StatsQueries.activity(yesterday).focusedMin

        let live = items.filter { $0.completedAt == nil && $0.deletedAt == nil }
        let blocks = live.filter { $0.prepParentId != nil && $0.dueAt.map { $0 >= today && $0 < tomorrow } == true }
        f.keys = live.filter { $0.kind == .deadline && $0.isKey }
            .compactMap { i in i.dueAt.map { (i, Planner.daysLeft($0, now: now, calendar: calendar)) } }
            .filter { (0...TodayGrouping.keyDays).contains($0.1) }
            .sorted { ($0.1, -$0.0.weight) < ($1.1, -$1.0.weight) }
            .prefix(3)
            .map { i, d in Key(title: i.title, daysLeft: d, blockMin: blocks.first { $0.prepParentId == i.id }?.estimateMin) }

        let open = live.filter { $0.kind == .task && $0.prepParentId == nil }
        func rank(_ i: Item) -> Int? {
            if i.isFocus { return 0 }
            guard let d = i.dueAt else { return 3 }
            return d >= today && d < tomorrow ? 1 : d < today ? 2 : nil      // later-dated work isn't today's
        }
        let todays = open.compactMap { i in rank(i).map { (i, $0) } }
        f.top = todays.sorted { ($0.1, $0.0.dueAt ?? .distantFuture) < ($1.1, $1.0.dueAt ?? .distantFuture) }.prefix(3).map(\.0)
        f.overdue = todays.filter { $0.1 == 2 }.count
        f.workMin = (todays.map(\.0) + blocks).map(\.estimateMin).reduce(0, +)

        let end = calendar.date(bySettingHour: 22, minute: 0, second: 0, of: now)!
        let from = max(now, calendar.date(bySettingHour: 8, minute: 0, second: 0, of: now)!)
        f.meetingMin = events.filter { !$0.isAllDay && !$0.isRoutine && $0.end > from && $0.start < end }
            .map { Int(min($0.end, end).timeIntervalSince(max($0.start, from)) / 60) }.reduce(0, +)
        f.freeMin = max(0, Int(end.timeIntervalSince(from) / 60) - f.meetingMin)
        f.weighCount = weighCount
        f.sortCount = sortCount
        f.streakDays = StatsQueries.streaks(items, checks: checks, now: now, calendar: calendar).map(\.days).max() ?? 0
        return f
    }

    static func hours(_ min: Int) -> String {
        min < 60 ? "\(min)m" : min % 60 < 15 || min % 60 >= 45 ? "\(Int((Double(min) / 60).rounded()))h" : "\(min / 60)½h"
    }

    static func when(_ days: Int) -> String { days == 0 ? "is today" : days == 1 ? "is tomorrow" : "in \(days) days" }

    /// Always available, instant: Key commitments by urgency with today's prep, then tasks, overdue, work vs free time.
    public static func template(_ f: Facts) -> Lines {
        var plan = [f.hour < 12 ? "Morning!" : f.hour < 17 ? "Afternoon!" : "Evening!"]
        for (n, k) in f.keys.enumerated() {
            plan.append("\(k.title) \(when(k.daysLeft))" + (k.blockMin.map { ": \(hours($0)) of prep\(n == 0 ? " today" : "")." } ?? "."))
        }
        let titles = f.top.map(\.title).joined(separator: ", ")
        plan.append(f.top.isEmpty ? (f.keys.isEmpty ? "Nothing on your list yet." : "Nothing else on the list.")
                    : f.keys.isEmpty ? "Start with \(titles)." : "Then \(titles).")
        if f.overdue > 0 { plan.append("\(f.overdue) overdue, worth clearing first.") }
        plan.append(f.workMin > 0 ? "About \(hours(f.workMin)) of work, \(hours(f.freeMin)) free." : "About \(hours(f.freeMin)) free.")
        let weigh = f.weighCount == 1 ? "Quick one: is this a big deal?" : "Quick one: are these a big deal?"
        let sort = f.sortCount > 0 ? "\(f.sortCount) calendar thing\(f.sortCount == 1 ? "" : "s") I couldn't place. Quick sort?" : "Calendar's all sorted."
        let big = "Anything big coming I should know about? Tests, applications, trips."
        let lockIn = f.streakDays >= 3 ? "\(f.streakDays)-day streak going. Pick the one thing that matters most." : "Pick the one thing that matters most."
        return Lines(plan: plan.joined(separator: " "), weigh: weigh, sort: sort, big: big, lockIn: lockIn)
    }

    static let system = """
        You are Cosmo, a small pixel mascot who is the user's personal assistant, walking them through their morning check-in. \
        Warm, brief, concrete. Never guilt-trip, never nag, no emoji.
        Reply with JSON only: {"plan":"...","lockIn":"..."}
        plan = today's plan in order, at most 45 words: a short hello, then each big commitment soonest first \
        as "<name> in N days: <prep> today", then the tasks, then work vs free time. \
        Copy names, day counts and durations exactly as given; never shorten a name. No clock times, nothing invented.
        lockIn = one line (max 18 words) inviting them to pick one focus and lock in.
        """

    static func prompt(_ f: Facts, calendar: Calendar = .current) -> String {
        let day = calendar.weekdaySymbols[(f.weekday - 1) % 7]
        let keys = f.keys.map { k in
            "\"\(k.title)\" \(when(k.daysLeft))" + (k.blockMin.map { ", \(hours($0)) of prep today" } ?? ", no prep today")
        }
        return """
            Today is \(day), \(f.hour):00. Yesterday: \(f.yesterdayDone) things done.
            Big commitments, soonest first: \(keys.isEmpty ? "none" : keys.joined(separator: "; ")).
            Tasks: \(f.top.isEmpty ? "none" : f.top.map { "\"\($0.title)\"" }.joined(separator: "; ")). \(f.overdue) overdue.
            Work today: \(hours(f.workMin)). Free: \(hours(f.freeMin)). Best habit streak: \(f.streakDays) days.
            """
    }

    struct Phrased: Codable { var plan, lockIn: String }

    /// One model call. nil on bad output; the caller keeps the template.
    public static func phrase(_ f: Facts, generate: @Sendable (String, String) async throws -> String) async -> Lines? {
        guard let p = try? await ModelJSON.decode(Phrased.self, { try await generate(system, prompt(f)) }) else { return nil }
        var l = template(f)
        l.plan = p.plan
        l.lockIn = p.lockIn
        return l
    }
}
