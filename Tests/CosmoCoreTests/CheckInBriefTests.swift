import Foundation
import Testing
@testable import CosmoCore

@Suite struct CheckInBriefTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    func at(_ day: Int, _ h: Double) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: day))!.addingTimeInterval(h * 3600) }
    func item(_ id: Int64, _ title: String, _ kind: ItemKind = .task, min: Int = 15, due: Date? = nil, weight: Int = 1,
              focus: Bool = false, parent: Int64? = nil) -> Item {
        var i = Item(kind: kind, title: title, isFocus: focus, estimateMin: min, dueAt: due)
        i.id = id; i.weight = weight; i.prepParentId = parent
        return i
    }

    @Test func factsLeadWithKeyCommitmentsAndTodaysBlocks() {
        let now = at(23, 9)                                                  // Monday 9am
        var done = item(9, "Done", min: 30); done.completedAt = at(22, 15)
        let items = [
            item(1, "SAT", .deadline, due: at(29, 8), weight: 3),           // 6 days
            item(2, "Driving Test", .deadline, due: at(25, 17), weight: 2), // 2 days
            item(3, "Chem quiz", .deadline, due: at(24, 9), weight: 1),     // normal: not Key
            item(4, "SAT prep · 6 days", min: 90, due: at(23, 23.98), parent: 1),
            item(5, "Overdue", min: 20, due: at(21, 12)),
            item(6, "Focus", min: 60, focus: true),
            item(7, "Later", min: 60, due: at(26, 12)),
            done,
        ]
        let meet = CalendarEvent(id: "m", title: "Sync", start: at(23, 10), end: at(23, 12))
        let segs = [ActivitySegment(start: at(22, 9), end: at(22, 10), app: "Xcode", bundleId: "x", category: "Code", verdict: .on)]
        let f = CheckInBrief.facts(items: items, events: [meet], yesterday: segs, checks: [:], weighCount: 1, sortCount: 0,
                                   now: now, calendar: cal)
        #expect(f.keys.map(\.title) == ["Driving Test", "SAT"], "Key only, soonest first")
        #expect(f.keys.map(\.daysLeft) == [2, 6])
        #expect(f.keys.map(\.blockMin) == [nil, 90])
        #expect(f.top.map(\.title) == ["Focus", "Overdue"], "prep blocks aren't top tasks")
        #expect(f.overdue == 1)
        #expect(f.workMin == 90 + 20 + 60)
        #expect(f.meetingMin == 120)
        #expect(f.freeMin == 13 * 60 - 120)
        #expect(f.weighCount == 1 && f.askBig, "Mondays ask about big things")
        #expect(f.yesterdayDone == 1 && f.yesterdayFocusedMin == 60)
    }

    @Test func templateSaysTheOrderedPlan() {
        var f = CheckInBrief.Facts()
        f.weekday = 3; f.hour = 9; f.yesterdayDone = 3
        f.keys = [.init(title: "Driving Test", daysLeft: 2, blockMin: 45), .init(title: "SAT", daysLeft: 6, blockMin: 90)]
        f.top = [Item(kind: .task, title: "Essay")]
        f.workMin = 160; f.freeMin = 300; f.overdue = 1
        let l = CheckInBrief.template(f)
        #expect(l.plan == "Morning! Driving Test in 2 days: 45m of prep today. Yesterday: 3 done.")
        #expect(l.weigh.contains("big deal"))
        #expect(l.big.contains("Anything big coming"))
        f.keys = []; f.hour = 19
        #expect(CheckInBrief.template(f).plan.hasPrefix("Evening! Yesterday: 3 done."))
    }

    @Test func pointsRankByUrgencyAndAreNeverEmpty() {
        let free = CheckInBrief.points(CheckInBrief.Facts())                 // a free Saturday: nothing at all
        #expect(free.count >= 1 && !free[0].line.isEmpty)
        var f = CheckInBrief.Facts()
        f.keys = [.init(title: "Qualifier", daysLeft: 12, blockMin: nil, prepDone: 0, prepTotal: 4)]
        f.streakDays = 16; f.yesterdayFocusedMin = 100; f.focusWindow = 19
        let p = CheckInBrief.points(f)
        #expect(p.map(\.kind) == [.runway, .streak, .yesterday, .window, .rest])
        #expect(p[0].line == "Qualifier in 12 days, prep 0/4.")
        #expect(p.last?.kind == .rest)
    }

    @Test func promptCarriesTheFacts() {
        var f = CheckInBrief.Facts()
        f.keys = [.init(title: "SAT", daysLeft: 6, blockMin: 90)]
        f.top = [Item(kind: .task, title: "Essay")]
        let p = CheckInBrief.prompt(f, calendar: cal)
        #expect(p.contains("\"SAT\" in 6 days, 1½h of prep today"))
        #expect(p.contains("Essay"))
    }
}
