import Foundation

public struct ParsedCapture: Codable, Equatable, Sendable {
    public var kind: ItemKind
    public var title: String
    public var notes: String
    public var dueAt: Date?
    public var estimateMin: Int
    public var isFocus: Bool
    public var habitRule: String?
    /// Item.weight: 0 none … 3 huge.
    public var weight = 0
    public var context: String?
    public var estimateSource = EstimateSource.default

    public var item: Item {
        var i = Item(kind: kind, title: title, notes: notes, isFocus: isFocus, estimateMin: estimateMin, dueAt: dueAt,
                     habitRule: habitRule, weight: weight, estimateSource: estimateSource)
        i.context = context
        return i
    }

    /// Tags under the capture pill: kind, date, estimate.
    public func tags(now: Date, calendar: Calendar = .current) -> [String] {
        var tags = [kind.rawValue]
        if let rule = habitRule.flatMap(HabitRule.init(string:)) {
            let days = rule.weekdays.count == 7 ? "daily" : rule.weekdays == [2, 3, 4, 5, 6] ? "weekdays"
                : rule.weekdays.sorted().map { calendar.shortWeekdaySymbols[$0 - 1] }.joined(separator: " ")
            tags.append(rule.minute.map { "\(days) · \(Self.clock($0))" } ?? days)
        } else if let dueAt {
            let c = calendar.dateComponents([.hour, .minute], from: dueAt)
            let time = Self.clock(c.hour! * 60 + c.minute!)
            let day = calendar.isDate(dueAt, inSameDayAs: now) ? "Today"
                : calendar.isDate(dueAt, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now)!) ? "Tomorrow"
                : dueAt.formatted(.dateTime.month(.abbreviated).day())
            tags.append("\(day) · \(time)")
        }
        if estimateMin > 0 { tags.append(estimateMin < 60 || estimateMin % 60 != 0 ? "\(estimateMin)m" : "\(estimateMin / 60)h") }
        return tags
    }

    /// 1140 → "7:00p"
    static func clock(_ minute: Int) -> String {
        let h = minute / 60, m = minute % 60
        return String(format: "%d:%02d%@", h % 12 == 0 ? 12 : h % 12, m, h < 12 ? "a" : "p")
    }
}

/// Rule-based stand-in for the LLM capture parser. ponytail: English-only regexes; the LLM replaces this post-MVP.
public enum RuleParser {
    static let defaultTaskEstimate = 15
    static let defaultDayMinute = 9 * 60
    static let tonightMinute = 20 * 60
    static let maxTitleWords = 6
    static let defaultEventMinutes = 60
    static let eventPattern = #"\b(meeting|meet|call|appointment|appt|dentist|doctor|interview|lunch|dinner|coffee|class|lesson|practice|party)\b|\bat\s+(?!the\b)[a-z]"#

    /// Several captures in one breath: split on "and then", ";", newlines and "also". A bare "and" splits only when
    /// what's before it already has a date or habit ("dentist 3pm and finish essay"), so "salt and pepper" stays whole.
    public static func parseMany(_ raw: String, now: Date = .now, calendar: Calendar = .current) -> [ParsedCapture] {
        var out: [ParsedCapture] = []
        for part in raw.split(separator: #/(?i)\s+and\s+then\s+|;|\n|,?\s+also\s+/#) {
            var rest = String(part).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rest.isEmpty else { continue }
            while let r = rest.firstRange(of: #/(?i)\s+and\s+/#) {
                let left = parse(String(rest[..<r.lowerBound]), now: now, calendar: calendar)
                guard left.dueAt != nil || left.habitRule != nil else { break }
                out.append(left)
                rest = String(rest[r.upperBound...])
            }
            out.append(parse(rest, now: now, calendar: calendar))
        }
        return out.isEmpty ? [parse(raw, now: now, calendar: calendar)] : out
    }

    public static func parse(_ raw: String, now: Date = .now, calendar: Calendar = .current) -> ParsedCapture {
        var text = " " + raw.trimmingCharacters(in: .whitespacesAndNewlines) + " "
        var isFocus = false
        var kind = ItemKind.task
        var dueAt: Date?
        var habitRule: String?

        if text.hasPrefix(" !") { isFocus = true; text.remove(at: text.index(after: text.startIndex)) }
        if take(#"\bfocus\b"#, from: &text) != nil { isFocus = true }
        if take(#"^\s*(remind\s+me\s+(to\s+)?|reminder\s*:?\s*)"#, from: &text) != nil { kind = .reminder }
        var weight = 0
        if take(#"[,;]?\s*\b(this\s+is\s+|it'?s\s+|its\s+)?(huge|massive|super\s+important|really\s+important)\b"#, from: &text) != nil {
            weight = 3
        } else if take(#"[,;]?\s*\b(this\s+is\s+|it'?s\s+|its\s+)?(big|important|major)\b(?!\s+[a-z])"#, from: &text) != nil {
            weight = 2
        }

        if let rule = takeHabit(from: &text) {
            kind = .habit
            habitRule = rule.string
        } else {
            // NSDataDetector reads "SAT Dec 5" as Saturday Dec 5 and eats the title. ponytail: SAT/ACT only.
            text = text.replacingOccurrences(of: #"\b(SAT|ACT)\b"#, with: "$1_exam", options: .regularExpression)
            dueAt = takeDate(from: &text, now: now, calendar: calendar)
            text = text.replacingOccurrences(of: #"\b(SAT|ACT)_exam\b"#, with: "$1", options: .regularExpression)
        }

        // ponytail: keyword list; the LLM labels events properly.
        if kind == .task, dueAt != nil, raw.range(of: timeToken, options: [.regularExpression, .caseInsensitive]) != nil,
           text.range(of: eventPattern, options: [.regularExpression, .caseInsensitive]) != nil {
            kind = .event
        }

        var estimate: Int?
        if let m = take(#"\b(\d+(?:\.\d+)?)\s*(minutes?|mins?|m|hours?|hrs?|h)\b"#, from: &text), let n = Double(m[1]) {
            estimate = Int((m[2].hasPrefix("h") ? n * 60 : n).rounded())
        }
        var estimateMin = estimate ?? (kind == .reminder ? 0 : kind == .event ? defaultEventMinutes : defaultTaskEstimate)

        let parsedTitle = title(from: text)
        let finalTitle = parsedTitle.isEmpty ? title(from: raw) : parsedTitle
        // A dated test/quiz, or a dated thing the user called big: a deadline (its prep blocks carry the work).
        if kind == .task, dueAt != nil, weight >= Item.keyWeight || CalendarTriage.isDeadlineTitle(finalTitle) {
            kind = .deadline
            weight = max(weight, 1)
            if estimate == nil { estimateMin = 0 }
        }
        if estimateMin >= 60 && kind != .event && kind != .deadline { isFocus = true }
        var p = ParsedCapture(kind: kind, title: finalTitle, notes: raw, dueAt: dueAt,
                              estimateMin: estimateMin, isFocus: isFocus, habitRule: habitRule)
        p.weight = weight
        p.estimateSource = estimate == nil ? .default : .user
        return p
    }

    // MARK: habits

    static let weekdayPattern = #"(sun|mon|tue|tues|wed|thu|thur|thurs|fri|sat)(day|nesday|sday|urday|rsday)?"#

    static func weekday(_ s: String) -> Int? {
        ["sun", "mon", "tue", "wed", "thu", "fri", "sat"].firstIndex { s.lowercased().hasPrefix($0) }.map { $0 + 1 }
    }

    static func takeHabit(from text: inout String) -> HabitRule? {
        var days = Set<Int>()
        var defaultMinute: Int?
        if take(#"\b(every\s*day|each\s+day|daily)\b"#, from: &text) != nil { days = Set(1...7) }
        if let m = take(#"\b(?:every|each)\s+(morning|evening|night)\b"#, from: &text) {
            days = Set(1...7)
            defaultMinute = m[1] == "morning" ? 8 * 60 : tonightMinute
        }
        if take(#"\bevery\s+weekdays?\b"#, from: &text) != nil { days.formUnion([2, 3, 4, 5, 6]) }
        if take(#"\bevery\s+weekends?\b"#, from: &text) != nil { days.formUnion([1, 7]) }
        while let m = take(#"\bevery\s+"# + weekdayPattern + #"\b"#, from: &text), let d = weekday(m[1]) { days.insert(d) }
        guard !days.isEmpty else { return nil }
        return HabitRule(weekdays: days, minute: takeTime(from: &text, pmBias: false) ?? defaultMinute)
    }

    // MARK: dates

    /// The next `hour`:`minute` on a 12-hour clock (morning or evening), today or tomorrow.
    static func nextClock(hour: Int, minute: Int, now: Date, calendar: Calendar) -> Date? {
        let today = [hour, hour + 12].map { at($0 * 60 + minute, on: now, calendar: calendar) }
        return (today + today.map { calendar.date(byAdding: .day, value: 1, to: $0)! }).filter { $0 > now }.min()
    }

    static func takeDate(from text: inout String, now: Date, calendar: Calendar) -> Date? {
        if let m = take(#"\bin\s+(\d+)\s*(minutes?|mins?|m|hours?|hrs?|h)\b"#, from: &text), let n = Double(m[1]) {
            return now.addingTimeInterval(m[2].hasPrefix("h") ? n * 3600 : n * 60)
        }
        if take(#"\btonight\b"#, from: &text) != nil {
            return at(takeTime(from: &text, pmBias: true) ?? tonightMinute, on: now, calendar: calendar)
        }
        text = text.replacingOccurrences(of: #"\b(tmrw|tmr|tmrrw)\b"#, with: "tomorrow", options: [.regularExpression, .caseInsensitive])

        let detector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue)
        if let match = detector.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)), var date = match.date,
           let range = Range(match.range, in: text) {
            let phrase = String(text[range])
            text.replaceSubrange(range, with: " ")
            // "due friday 11:59pm" comes back as a range starting now; the end is the due time.
            if match.duration > 0 { date = date.addingTimeInterval(match.duration) }
            if phrase.range(of: timeToken, options: [.regularExpression, .caseInsensitive]) == nil {
                let minute = takeTime(from: &text, pmBias: false) ?? defaultDayMinute
                date = at(minute, on: date, calendar: calendar)
            } else if let typed = phrase.firstMatch(of: /^\s*(?:at\s+)?(\d{1,2})(?::\d{2})?\s*$/).flatMap({ Int($0.1) }), typed <= 12 {
                // "at 8" with no am/pm: the detector picks today's 8:00 even when it's past; take the next 8 o'clock instead.
                let c = calendar.dateComponents([.hour, .minute], from: date)
                return nextClock(hour: c.hour! % 12, minute: c.minute!, now: now, calendar: calendar)
            } else if phrase.range(of: #"^\s*(at\s+)?(\d{1,2}(:\d{2})?\s*(am|pm)?|noon|midnight)\s*$"#,
                                   options: [.regularExpression, .caseInsensitive]) != nil, date < now {
                date = calendar.date(byAdding: .day, value: 1, to: date)!   // a bare time already past means tomorrow
            }
            // "nov 3" said on Nov 20 means next year's Nov 3
            if date < calendar.startOfDay(for: now), phrase.range(of: #"\d{4}"#, options: .regularExpression) == nil {
                date = calendar.date(byAdding: .year, value: 1, to: date)!
            }
            return date
        }
        // NSDataDetector misses abbreviations like "sat".
        if let m = take(#"\b(on\s+)?"# + weekdayPattern + #"\b"#, from: &text), let target = weekday(m[2]) {
            var day = calendar.date(byAdding: .day, value: 1, to: now)!
            while calendar.component(.weekday, from: day) != target { day = calendar.date(byAdding: .day, value: 1, to: day)! }
            return at(takeTime(from: &text, pmBias: false) ?? defaultDayMinute, on: day, calendar: calendar)
        }
        // "at 8" / "8:00" with no am/pm: the next 8 o'clock, morning or evening.
        if let m = take(#"\bat\s+(\d{1,2})(?::(\d{2}))?\b(?!\s*(am|pm))"#, from: &text)
            ?? take(#"\b(\d{1,2}):(\d{2})\b(?!\s*(am|pm))"#, from: &text), let h = Int(m[1]), (1...12).contains(h) {
            return nextClock(hour: h % 12, minute: Int(m[2]) ?? 0, now: now, calendar: calendar)
        }
        if let minute = takeTime(from: &text, pmBias: false) {
            let date = at(minute, on: now, calendar: calendar)
            return date < now ? calendar.date(byAdding: .day, value: 1, to: date)! : date
        }
        return nil
    }

    static let timeToken = #"\d\s*(am|pm)\b|\d:\d\d|\bnoon\b|\bmidnight\b|\bat\s+\d"#

    /// Minutes after midnight. Bare "at 3" reads as afternoon (or evening with pmBias).
    static func takeTime(from text: inout String, pmBias: Bool) -> Int? {
        if take(#"\b(at\s+)?noon\b"#, from: &text) != nil { return 12 * 60 }
        if take(#"\b(at\s+)?midnight\b"#, from: &text) != nil { return 23 * 60 + 59 }
        if let m = take(#"\b(?:at\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)\b"#, from: &text), var h = Int(m[1]), h <= 12 {
            h = h % 12 + (m[3].lowercased() == "pm" ? 12 : 0)
            return h * 60 + (Int(m[2]) ?? 0)
        }
        if let m = take(#"\bat\s+(\d{1,2})(?::(\d{2}))?\b"#, from: &text) ?? take(#"\b(\d{1,2}):(\d{2})\b"#, from: &text),
           var h = Int(m[1]), h < 24 {
            if h < 12 && (pmBias || h < 7) { h += 12 }
            return h * 60 + (Int(m[2]) ?? 0)
        }
        return nil
    }

    static func at(_ minute: Int, on day: Date, calendar: Calendar) -> Date {
        calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day)!
    }

    // MARK: text

    static func title(from text: String) -> String {
        var t = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        let dangling = #"(?i)[\s,;:.\-]*\b(on|by|at|due|for|before|in|this|next|to)\s*$"#
        while t.range(of: dangling, options: .regularExpression) != nil {
            t = t.replacingOccurrences(of: dangling, with: "", options: .regularExpression)
        }
        t = t.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        let words = t.split(separator: " ")
        if words.count > maxTitleWords { t = words.prefix(maxTitleWords).joined(separator: " ") + "…" }
        return t.prefix(1).uppercased() + t.dropFirst()
    }

    /// Removes the first case-insensitive match and returns its capture groups ("" for unmatched groups).
    static func take(_ pattern: String, from text: inout String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(m.range, in: text) else { return nil }
        let groups = (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
        text.replaceSubrange(whole, with: " ")
        return groups
    }
}
