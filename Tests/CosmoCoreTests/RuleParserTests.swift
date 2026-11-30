import Foundation
import Testing
@testable import CosmoCore

/// NSDataDetector reads relative words ("tomorrow") against the real clock, so these tests use `.now`.
@Suite struct RuleParserTests {
    let now = Date.now
    let cal = Calendar.current

    func parse(_ s: String) -> ParsedCapture { RuleParser.parse(s, now: now, calendar: cal) }
    func hm(_ d: Date?) -> [Int] { d.map { [cal.component(.hour, from: $0), cal.component(.minute, from: $0)] } ?? [] }
    func md(_ d: Date?) -> [Int] { d.map { [cal.component(.month, from: $0), cal.component(.day, from: $0)] } ?? [] }
    func day(_ offset: Int) -> [Int] { md(cal.date(byAdding: .day, value: offset, to: now)) }

    @Test func midtermWithDateAndTime() {
        let p = parse("physics midterm dec 9 8am")
        #expect(p.kind == .deadline)
        #expect(p.title == "Physics midterm")
        #expect(md(p.dueAt) == [12, 9])
        #expect(hm(p.dueAt) == [8, 0])
        #expect(p.notes == "physics midterm dec 9 8am")
    }

    @Test func satIsAnExamInsideAHabit() {
        let p = parse("study sat every day 7pm")
        #expect(p.kind == .habit)
        #expect(p.habitRule == "1234567@19:00")
        #expect(p.title == "Study sat")
        #expect(p.dueAt == nil)
    }

    @Test func relativeMinutes() {
        let p = parse("call dentist in 2 minutes")
        #expect(p.kind == .task)
        #expect(p.title == "Call dentist")
        #expect(abs(p.dueAt!.timeIntervalSince(now) - 120) < 1)
        #expect(p.estimateMin == 15, "the relative phrase is not an estimate")
    }

    @Test func relativeHourIsNotAnEstimate() {
        let p = parse("call mom in 1 hour")
        #expect(abs(p.dueAt!.timeIntervalSince(now) - 3600) < 1)
        #expect(p.estimateMin == 15)
        #expect(!p.isFocus)
    }

    @Test func reminderTonight() {
        let p = parse("remind me to take out the trash tonight")
        #expect(p.kind == .reminder)
        #expect(p.title == "Take out the trash")
        #expect(md(p.dueAt) == day(0))
        #expect(hm(p.dueAt) == [20, 0])
        #expect(p.estimateMin == 0)
    }

    @Test func tonightAtBareHourIsEvening() {
        let p = parse("dinner tonight at 9")
        #expect(p.title == "Dinner")
        #expect(hm(p.dueAt) == [21, 0])
    }

    @Test func tomorrowWithoutTimeIsNineAM() {
        let p = parse("pay rent tomorrow")
        #expect(p.title == "Pay rent")
        #expect(md(p.dueAt) == day(1))
        #expect(hm(p.dueAt) == [9, 0])
    }

    @Test func tmrwAbbreviation() {
        let p = parse("pay rent tmrw at 5pm")
        #expect(p.title == "Pay rent")
        #expect(md(p.dueAt) == day(1))
        #expect(hm(p.dueAt) == [17, 0])
    }

    @Test func weekdayAbbreviation() {
        let p = parse("restring rackets sat")
        #expect(p.title == "Restring rackets")
        #expect(cal.component(.weekday, from: p.dueAt!) == 7)
        #expect(p.dueAt! > now)
        #expect(p.dueAt!.timeIntervalSince(now) <= 7 * 86400)
    }

    @Test func explicitEstimateHoursMakesFocus() {
        let p = parse("write essay 2h")
        #expect(p.title == "Write essay")
        #expect(p.estimateMin == 120)
        #expect(p.isFocus)
        #expect(p.dueAt == nil)
    }

    @Test func explicitEstimateMinutes() {
        let p = parse("reply to sponsor 30m")
        #expect(p.title == "Reply to sponsor")
        #expect(p.estimateMin == 30)
        #expect(!p.isFocus)
    }

    @Test func fractionalHours() {
        #expect(parse("ship onboarding fix 1.5 hrs").estimateMin == 90)
    }

    @Test func bangMakesFocus() {
        let p = parse("!order string")
        #expect(p.isFocus)
        #expect(p.title == "Order string")
    }

    @Test func focusWordMakesFocus() {
        let p = parse("focus intake cad")
        #expect(p.isFocus)
        #expect(p.title == "Intake cad")
    }

    @Test func dailyHabit() {
        let p = parse("footwork drills daily")
        #expect(p.kind == .habit)
        #expect(p.habitRule == "1234567")
        #expect(p.title == "Footwork drills")
    }

    @Test func eachMorningHabit() {
        let p = parse("stretch each morning")
        #expect(p.habitRule == "1234567@08:00")
        #expect(p.title == "Stretch")
    }

    @Test func everyWeekdayNameHabit() {
        let p = parse("piano every monday 6pm")
        #expect(p.kind == .habit)
        #expect(p.habitRule == "2@18:00")
        #expect(p.title == "Piano")
    }

    @Test func everyWeekdayHabit() {
        #expect(parse("review inbox every weekday").habitRule == "23456")
    }

    @Test func plainTask() {
        let p = parse("buy milk")
        #expect(p == ParsedCapture(kind: .task, title: "Buy milk", notes: "buy milk", dueAt: nil, estimateMin: 15, isFocus: false, habitRule: nil))
    }

    @Test func byDateDropsPreposition() {
        let p = parse("renew passport by jan 15")
        #expect(p.title == "Renew passport")
        #expect(md(p.dueAt) == [1, 15])
        #expect(hm(p.dueAt) == [9, 0])
    }

    @Test func longTitleCappedAtSixWords() {
        let raw = "this is a very long capture that goes on and on"
        let p = parse(raw)
        #expect(p.title == "This is a very long capture…")
        #expect(p.notes == raw)
    }

    @Test func reminderColonNoon() {
        let p = parse("reminder: standup at noon")
        #expect(p.kind == .reminder)
        #expect(p.title == "Standup")
        #expect(hm(p.dueAt) == [12, 0])
    }

    @Test func tagsDescribeTheParse() {
        let p = parse("physics midterm dec 9 8am")
        #expect(p.tags(now: now) == ["deadline", "Dec 9 · 8:00a"])
        #expect(parse("study sat every day 7pm").tags(now: now) == ["habit", "daily · 7:00p", "15m"])
    }

    @Test func pastDateWithoutYearRollsToNextYear() {
        let past = cal.date(byAdding: .day, value: -3, to: now)!
        let phrase = past.formatted(.dateTime.month(.abbreviated).day()).lowercased()   // e.g. "nov 17"
        let p = parse("dentist \(phrase)")
        #expect(p.dueAt! > now, "\(phrase) → \(p.dueAt!)")
        #expect(md(p.dueAt) == md(past))
    }

    @Test func bareHourPicksNextOccurrence() {
        for text in ["call mom at 8", "call mom 8:00"] {
            let p = parse(text)
            #expect(p.title == "Call mom")
            #expect(p.dueAt! > now, "\(text)")
            #expect(p.dueAt!.timeIntervalSince(now) <= 12 * 3600, "\(text) → \(p.dueAt!)")
            #expect([8, 20].contains(cal.component(.hour, from: p.dueAt!)))
        }
    }

    @Test func twentyFourHourTimeKeepsItsHour() {
        let p = parse("call mom at 15:30")
        #expect(cal.component(.hour, from: p.dueAt!) == 15)
        #expect(p.dueAt! > now)
    }

    @Test func emptyTitleFallsBackToRawText() {
        #expect(parse("tomorrow 3pm").title == "Tomorrow 3pm")
        #expect(parse("remind me at 5").title == "Remind me at 5")
    }

    // MARK: multi-item + events

    func many(_ s: String) -> [ParsedCapture] { RuleParser.parseMany(s, now: now, calendar: cal) }

    @Test func parseManySplitsTheVerificationSentence() {
        let ps = many("dentist friday 3pm and finish essay by thursday, also gym every day at 7")
        #expect(ps.map(\.kind) == [.event, .task, .habit])
        #expect(ps.map(\.title) == ["Dentist", "Finish essay", "Gym"])
        #expect(hm(ps[0].dueAt) == [15, 0])
    }

    @Test func parseManySplitsOnSeparators() {
        #expect(many("email prof; buy milk\nwalk dog").count == 3)
        #expect(many("email prof and then buy milk").count == 2)
        #expect(many("email prof also buy milk").map(\.title) == ["Email prof", "Buy milk"])
    }

    @Test func plainAndStaysOneItem() {
        #expect(many("buy salt and pepper").map(\.title) == ["Buy salt and pepper"])
        #expect(many("call mom and dad at 5").count == 1)
    }

    @Test func timedMeetingCallOrPlaceIsAnEvent() {
        #expect(parse("team meeting tomorrow 10am").kind == .event)
        #expect(parse("call with Sam friday 2pm").kind == .event)
        #expect(parse("lunch at Tartine tomorrow noon").kind == .event)
        #expect(parse("team meeting tomorrow 10am").estimateMin == 60)
        #expect(parse("submit essay friday 3pm").kind == .task)
        #expect(parse("team meeting notes").kind == .task)      // no time → not an event
        #expect(parse("remind me to call mom at 5pm").kind == .reminder)
    }

    @Test func importanceWordsSetWeightAndMakeDatedThingsDeadlines() {
        let sat = RuleParser.parse("SAT Dec 5, this is huge", now: now)
        #expect(sat.kind == .deadline && sat.weight == 3)
        #expect(sat.title == "SAT")
        let quiz = RuleParser.parse("physics quiz friday", now: now)
        #expect(quiz.kind == .deadline && quiz.weight == 1)
        let essay = RuleParser.parse("finish essay by friday, important", now: now)
        #expect(essay.kind == .deadline && essay.weight == 2)
        #expect(RuleParser.parse("study for physics quiz friday", now: now).kind == .task)
        #expect(RuleParser.parse("buy milk", now: now).weight == 0)
        #expect(RuleParser.parse("read 30 minutes", now: now).estimateSource == .user)
    }
}
