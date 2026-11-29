import Foundation
import Testing
@testable import CosmoCore

@Suite struct CalendarTriageTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func ev(_ title: String, allDay: Bool = false, hours: Double = 1, attendees: Int = 0, type: String = "local",
            cal: String = "Home", url: Bool = false, id: String? = nil, inDays: Double = 1) -> CalendarEvent {
        let start = now.addingTimeInterval(inDays * 86_400)
        return CalendarEvent(id: id ?? title, title: title, start: start, end: start.addingTimeInterval(allDay ? 86_400 : hours * 3600),
                             isAllDay: allDay, attendees: attendees, calendarTitle: cal, calendarType: type, hasURL: url)
    }

    @Test func keyStripsDigitsAndDates() {
        #expect(CalendarTriage.key("Essay #2 due Nov 3rd") == "essay due")
        #expect(CalendarTriage.key("Essay 3 due — Dec 1") == "essay due")
    }

    @Test func rules() {
        #expect(CalendarTriage.rule(ev("Mom", allDay: true, type: "birthday")) == .event)
        #expect(CalendarTriage.rule(ev("Thanksgiving", allDay: true, cal: "US Holidays")) == .event)
        #expect(CalendarTriage.rule(ev("Team sync", attendees: 3)) == .event)
        #expect(CalendarTriage.rule(ev("Chat", url: true)) == .event)
        #expect(CalendarTriage.rule(ev("Essay due", allDay: true)) == .deadline)
        #expect(CalendarTriage.rule(ev("Pay rent", hours: 0)) == .deadline)
        #expect(CalendarTriage.rule(ev("Ops")) == nil)
        #expect(CalendarTriage.rule(ev("Pay rent", hours: 1)) == nil)        // a timed block isn't obviously a deadline
    }

    @Test func importanceRules() {
        #expect(CalendarTriage.rule(ev("Driving Test")) == .deadline)                       // timed, still a deadline
        #expect(CalendarTriage.rule(ev("APUSH Quiz: Ch 19-20", attendees: 30)) == .deadline) // before the attendee check
        #expect(CalendarTriage.rule(ev("Final: AP Lang", hours: 2)) == .deadline)
        #expect(CalendarTriage.rule(ev("Study for chem test", hours: 1.5)) == nil)          // a work block, not the test
        var school = ev("School", hours: 7); school.recurring = true
        #expect(CalendarTriage.rule(school) == .event)
        var practice = ev("Judging Practice (Online)"); practice.occurrences = 2
        #expect(CalendarTriage.rule(practice) == .event)
    }

    @Test func ruleBeatsCachedModelVerdictButNotTheUser() throws {
        let t = CalendarTriage()
        let quiz = ev("APUSH Quiz: Ch 19-20")
        let model = ["apush quiz ch": CalendarVerdict(key: "apush quiz ch", verdict: .task, source: .model)]
        #expect(t.verdict(quiz, cache: model, enqueue: false) == .deadline)
        let user = ["apush quiz ch": CalendarVerdict(key: "apush quiz ch", verdict: .event, source: .user)]
        #expect(t.verdict(quiz, cache: user, enqueue: false) == .event)
    }

    @Test func deadlinesGetModelWeightAndUnsureOnesAsk() async throws {
        let store = try Store(path: nil)
        let triage = CalendarTriage()
        let events = [ev("Driving Test"), ev("APUSH Quiz: Ch 19-20", hours: 1.5)]
        var s = try triage.sort(events, store: store, modelReady: true, now: now)
        #expect(s.imported == 2 && s.weigh.isEmpty)                          // weights pending with the model
        #expect(Set(triage.pending.keys) == ["driving test", "apush quiz ch"])
        try await triage.runBatch(store: store, now: now) { system, _ in
            #expect(system.contains("weight"))
            return #"{"results":[{"key":"driving test","verdict":"deadline","weight":3,"confidence":0.9},{"key":"apush quiz ch","verdict":"task","weight":2,"confidence":0.5}]}"#
        }
        s = try triage.sort(events, store: store, modelReady: true, now: now)
        let items = try store.activeItems()
        #expect(items.map(\.kind) == [.deadline, .deadline])                // the quiz stays a deadline by rule
        #expect(items.map(\.weight) == [3, 1])                              // unsure weight → normal until answered
        #expect(items[0].dueAt == events[0].start)                           // a test you sit: due when it starts
        #expect(s.weigh.map(\.title) == ["APUSH Quiz: Ch 19-20"])
        try store.setCalendarVerdict(CalendarVerdict(key: "apush quiz ch", verdict: .deadline, source: .user, weight: 2))
        s = try triage.sort(events, store: store, modelReady: true, now: now)
        #expect(s.weigh.isEmpty)
        #expect(try store.activeItems().map(\.weight) == [3, 2])
    }

    @Test func importsThatTurnOutRoutineAreRemoved() throws {
        let store = try Store(path: nil)
        try store.setCalendarVerdict(CalendarVerdict(key: "judging practice online", verdict: .task, source: .model))
        let one = ev("Judging Practice (Online)")
        _ = try CalendarTriage().sort([one], store: store, modelReady: true, now: now)
        #expect(try store.activeItems().count == 1)
        var two = [one, ev("Judging Practice (Online)", id: "p2", inDays: 3)]
        for i in two.indices { two[i].occurrences = 2 }
        let s = try CalendarTriage().sort(two, store: store, modelReady: true, now: now)
        #expect(try store.activeItems().isEmpty && s.context.count == 2)
    }

    @Test func modelBatchStoresLowConfidenceAsAskAndImports() async throws {
        let store = try Store(path: nil)
        let triage = CalendarTriage()
        let events = [ev("Essay due", allDay: true), ev("Team sync", attendees: 2), ev("Ops"), ev("Write lab report", hours: 2)]
        var s = try triage.sort(events, store: store, modelReady: true, now: now)
        #expect(s.imported == 1 && s.ask.isEmpty)                            // "Essay due" by rule; three queued (its weight)
        #expect(Set(triage.pending.keys) == ["essay due", "ops", "write lab report"])
        let n = try await triage.runBatch(store: store, now: now) { _, _ in
            #"{"results":[{"key":"ops","verdict":"task","confidence":0.4},{"key":"write lab report","verdict":"task","confidence":0.9}]}"#
        }
        #expect(n == 2)
        s = try triage.sort(events, store: store, modelReady: true, now: now)
        #expect(s.ask.map(\.title) == ["Ops"])
        #expect(s.imported == 1)                                             // the lab report; the essay is already there
        let items = try store.activeItems()
        #expect(Set(items.map(\.title)) == ["Essay due", "Write lab report"])
        #expect(items.first { $0.title == "Write lab report" }?.estimateMin == 120)

        // Moved event moves its item; no duplicate.
        var moved = events[3]
        moved.start += 3600; moved.end += 3600
        _ = try triage.sort([moved], store: store, modelReady: true, now: now)
        #expect(try store.activeItems().filter { $0.title == "Write lab report" }.map(\.dueAt) == [moved.start])
    }

    @Test func failedBatchRequeuesAndNoModelMeansAsk() async throws {
        let store = try Store(path: nil)
        let triage = CalendarTriage()
        _ = try triage.sort([ev("Ops")], store: store, modelReady: true, now: now)
        await #expect(throws: (any Error).self) { try await triage.runBatch(store: store, now: now) { _, _ in "nope" } }
        #expect(triage.pending.keys.contains("ops"))
        let s = try CalendarTriage().sort([ev("Ops"), ev("Ops", id: "2")], store: store, modelReady: false, now: now)
        #expect(s.ask.count == 1)                                            // one question per key
    }
}

@Suite struct CheckInBriefTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    func at(_ day: Int, _ h: Double) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: day))!.addingTimeInterval(h * 3600) }

    @Test func factsPickTopTasksMeetingsAndFreeTime() {
        let now = at(23, 9)                                                  // Monday 9am
        var done = Item(kind: .task, title: "Done", estimateMin: 30); done.completedAt = at(22, 15)
        let items = [
            Item(kind: .task, title: "Later", estimateMin: 60, dueAt: at(25, 12)),
            Item(kind: .task, title: "Overdue", estimateMin: 20, dueAt: at(21, 12)),
            Item(kind: .task, title: "Due today", estimateMin: 45, dueAt: at(23, 17)),
            Item(kind: .task, title: "Focus", isFocus: true, estimateMin: 90),
            Item(kind: .task, title: "Undated", estimateMin: 15),
            done,
        ]
        let meet = CalendarEvent(id: "m", title: "Sync", start: at(23, 10), end: at(23, 12))
        let segs = [ActivitySegment(start: at(22, 9), end: at(22, 10), app: "Xcode", bundleId: "x", category: "Code", verdict: .on)]
        let f = CheckInBrief.facts(items: items, events: [meet], yesterday: segs, checks: [:], prepCount: 2, sortCount: 1, now: now, calendar: cal)
        #expect(f.top.map(\.title) == ["Focus", "Due today", "Overdue"])
        #expect(f.overdue == 1)
        #expect(f.workMin == 90 + 45 + 20 + 15)
        #expect(f.meetingMin == 120)
        #expect(f.freeMin == 13 * 60 - 120)
        #expect(f.yesterdayDone == 1 && f.yesterdayFocusedMin == 60)
        #expect(f.weekday == 2 && f.hour == 9)
    }

    @Test func templatePicksLinesByFact() {
        var f = CheckInBrief.Facts()
        f.weekday = 2; f.yesterdayDone = 3; f.yesterdayFocusedMin = 120; f.meetingMin = 120; f.freeMin = 180
        f.workMin = 200; f.overdue = 2; f.prepCount = 1; f.streakDays = 4
        f.top = [Item(kind: .task, title: "x")]
        let l = CheckInBrief.template(f)
        #expect(l.greeting == "Morning! Fresh week. Yesterday you got 3 done and focused 2h.")
        #expect(l.today == "Big day, so let's keep it tight. 2h of meetings, about 3h free. 2 overdue, worth clearing first.")
        #expect(l.prep.hasPrefix("I lined up 1 prep step overnight"))
        #expect(l.sort == "Calendar's all sorted.")
        #expect(l.focus.hasPrefix("4-day streak"))
        f.weekday = 4; f.yesterdayDone = 0; f.workMin = 30; f.meetingMin = 0
        #expect(CheckInBrief.template(f).greeting == "Morning! Yesterday was quiet. Clean slate today.")
        #expect(CheckInBrief.template(f).today.hasPrefix("Light day. About 3h free."))
        f.hour = 19
        #expect(CheckInBrief.template(f).greeting.hasPrefix("Evening!"))
    }
}
