import Foundation
import Testing
@testable import CosmoCore

@Suite struct NagEngineTests {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }
    var t0: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15))! }   // Fri 3pm
    let max = NagSettings(push: 1)
    let gentle = NagSettings(push: 3)
    func m(_ minutes: Double) -> Date { t0.addingTimeInterval(minutes * 60) }

    func task(due: Date?) -> Item {
        var i = Item(kind: .task, title: "Restring 3 rackets", dueAt: due, createdAt: t0.addingTimeInterval(-86400))
        i.id = 1
        return i
    }

    /// Applies the engine's state updates to `item`, returns what it asked to deliver.
    @discardableResult
    func tick(_ item: inout Item, _ now: Date, _ s: NagSettings, checked: Set<Int64> = []) -> [Delivery] {
        var out: [Delivery] = []
        for action in NagEngine.evaluate([item], checkedHabits: checked, now: now, settings: s, calendar: cal) {
            switch action {
            case let .update(id, level, next):
                #expect(id == item.id)
                item.nagLevel = level
                item.nextNagAt = next
            case let .deliver(_, d): out.append(d)
            }
        }
        return out
    }

    @Test func escalatesZeroToFourAtMax() {
        var i = task(due: t0)
        #expect(tick(&i, m(-180), max) == []); #expect(i.nagLevel == 0)
        #expect(tick(&i, m(-60), max) == []); #expect(i.nagLevel == 1)
        #expect(tick(&i, m(0), max) == [.banner]); #expect(i.nagLevel == 2)
        #expect(tick(&i, m(14), max) == []); #expect(i.nagLevel == 2)
        #expect(tick(&i, m(15), max) == [.panel]); #expect(i.nagLevel == 3)
        #expect(tick(&i, m(29), max) == [])
        #expect(tick(&i, m(30), max) == [.takeover]); #expect(i.nagLevel == 4)
        #expect(tick(&i, m(39), max) == [])
        #expect(tick(&i, m(40), max) == [.takeover], "takeover repeats every 10m")
    }

    @Test func gentleTriplesTheTimings() {
        var i = task(due: t0)
        #expect(tick(&i, m(0), gentle) == [.banner])
        #expect(tick(&i, m(44), gentle) == [])
        #expect(tick(&i, m(45), gentle) == [.panel])
        #expect(tick(&i, m(89), gentle) == [])
        #expect(tick(&i, m(90), gentle) == [.takeover])
        #expect(tick(&i, m(119), gentle) == [])
        #expect(tick(&i, m(120), gentle) == [.takeover])
    }

    @Test func snoozeDropsOneLevelForThirtyMinutes() {
        var i = task(due: t0)
        tick(&i, m(0), max)
        tick(&i, m(15), max)
        #expect(i.nagLevel == 3)
        i = NagEngine.snooze(i, now: m(16), settings: max)
        #expect(i.nagLevel == 2)
        #expect(i.snoozeCount == 1)
        #expect(tick(&i, m(45), max) == [])
        #expect(i.nagLevel == 2)
        #expect(tick(&i, m(46), max) == [.panel], "back up one level after 30m")
        #expect(i.nagLevel == 3)
    }

    @Test func snoozeFromBannerComesBackAsBanner() {
        var i = task(due: t0)
        tick(&i, m(0), max)
        i = NagEngine.snooze(i, now: m(1), settings: max)
        #expect(i.nagLevel == 1)
        #expect(tick(&i, m(30), max) == [])
        #expect(tick(&i, m(31), max) == [.banner])
    }

    @Test func thirdSnoozeMakesNextNagTheDecisionCard() {
        var i = task(due: t0)
        var now = m(0)
        #expect(tick(&i, now, max) == [.banner])
        for round in 1...3 {
            i = NagEngine.snooze(i, now: now, settings: max)
            now = now.addingTimeInterval(30 * 60)
            let delivered = tick(&i, now, max)
            #expect(delivered == (round < 3 ? [.banner] : [.decision]), "round \(round)")
        }
        #expect(i.snoozeCount == 3)
    }

    @Test func completionClearsTheNag() {
        var i = task(due: t0)
        tick(&i, m(0), max)
        tick(&i, m(15), max)
        i.completedAt = m(16)
        #expect(tick(&i, m(30), max) == [])
        #expect(i.nagLevel == 0)
        #expect(i.nextNagAt == nil)
    }

    @Test func deletedOrUndatedItemsNeverNag() {
        var undated = task(due: nil)
        #expect(tick(&undated, m(0), max) == [])
        var deleted = task(due: t0)
        deleted.deletedAt = m(-1)
        #expect(tick(&deleted, m(30), max) == [])
        #expect(NagEngine.evaluate([undated, deleted], checkedHabits: [], now: m(30), settings: max, calendar: cal).isEmpty)
    }

    @Test func habitsNagOnlyInsideTheirWindow() {
        var h = Item(kind: .habit, title: "Footwork drills", habitRule: "1234567@19:00", createdAt: t0)
        h.id = 1
        let seven = cal.date(bySettingHour: 19, minute: 0, second: 0, of: t0)!
        #expect(tick(&h, cal.date(bySettingHour: 12, minute: 0, second: 0, of: t0)!, max) == [])
        #expect(h.nagLevel == 0)
        #expect(tick(&h, seven.addingTimeInterval(-90 * 60), max) == []); #expect(h.nagLevel == 1)
        #expect(tick(&h, seven, max) == [.banner])
        // checked off → quiet
        #expect(tick(&h, seven.addingTimeInterval(15 * 60), max, checked: [1]) == [])
        #expect(h.nagLevel == 0)

        // a Sunday-only habit is silent on Friday evening, and yesterday's level resets
        var sunday = Item(kind: .habit, title: "Weekly review", habitRule: "1@19:00", createdAt: t0)
        sunday.id = 1
        sunday.nagLevel = 4
        sunday.nextNagAt = seven
        #expect(tick(&sunday, seven.addingTimeInterval(3600), max) == [])
        #expect(sunday.nagLevel == 0)
    }

    @Test func debugTimeScaleTurnsMinutesIntoSeconds() {
        var i = task(due: t0)
        let fast = NagSettings(push: 1, timeScale: 1.0 / 60)
        #expect(tick(&i, t0, fast) == [.banner])
        #expect(tick(&i, t0.addingTimeInterval(15), fast) == [.panel])
        #expect(tick(&i, t0.addingTimeInterval(30), fast) == [.takeover])
    }

    @Test func doItNowClearsTheNagAndBumpsToFocus() {
        var i = task(due: t0)
        i.snoozeCount = 3
        tick(&i, m(0), max)
        i = NagEngine.doItNow(i, now: m(1), settings: max)
        #expect(i.nagLevel == 0)
        #expect(i.isFocus)
        #expect(i.scheduledStart == m(1))
        #expect(tick(&i, m(20), max) == [], "quiet for a while after committing")
    }

    @Test func rescheduleResetsLadderAndSnoozes() {
        var i = task(due: t0)
        i.snoozeCount = 3
        tick(&i, m(0), max)
        i = NagEngine.reschedule(i, to: m(24 * 60))
        #expect(i.dueAt == m(24 * 60))
        #expect(i.nagLevel == 0)
        #expect(i.snoozeCount == 0)
        #expect(tick(&i, m(60), max) == [])
    }

    @Test func iconLevelIsTheHighestActiveLevel() {
        var a = task(due: t0); a.nagLevel = 1
        var b = task(due: t0); b.id = 2; b.nagLevel = 3
        var c = task(due: t0); c.id = 3; c.nagLevel = 4; c.completedAt = t0
        #expect(NagEngine.iconLevel([a, b, c]) == 3)
        #expect(NagEngine.iconLevel([]) == 0)
    }

    @Test func dueTimeIsPublicForHabitsAndTasks() {
        var h = Item(kind: .habit, title: "h", habitRule: "1234567@19:00", createdAt: t0)
        h.id = 1
        #expect(NagEngine.dueTime(h, now: t0, calendar: cal) == cal.date(bySettingHour: 19, minute: 0, second: 0, of: t0))
        #expect(NagEngine.dueTime(task(due: t0), now: t0, calendar: cal) == t0)
    }

    @Test func deadlinesAndPrepBlocksNeverNag() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var test = Item(kind: .deadline, title: "Driving test", dueAt: now.addingTimeInterval(-600)); test.id = 1
        var prep = Item(kind: .task, title: "SAT prep · 6 days", dueAt: now.addingTimeInterval(-600)); prep.id = 2; prep.prepParentId = 9
        #expect(NagEngine.evaluate([test, prep], checkedHabits: [], now: now, settings: NagSettings()).isEmpty)
    }
}
