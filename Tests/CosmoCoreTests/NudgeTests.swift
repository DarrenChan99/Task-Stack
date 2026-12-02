import Foundation
import Testing
@testable import CosmoCore

@Suite struct NudgeTests {
    typealias Context = Nudge.Context
    typealias State = Nudge.State
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .gmt; return c }
    /// 2027-01-15 14:00 GMT
    let t0 = Date(timeIntervalSince1970: 1_800_021_600)
    func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }
    func off(_ a: Double, _ b: Double) -> ActivitySegment {
        ActivitySegment(start: at(a), end: at(b), app: "Safari", bundleId: "x.Safari", url: "https://youtube.com", category: "YouTube", verdict: .off)
    }
    func run(_ min: Double, locked: Bool = false, ctx: Context = .init(), state: State = .init(), start: Double = 0) -> Nudge.Result? {
        Nudge.evaluate([off(start, start + min)], now: at(start + min), lockedIn: locked, ctx: ctx, state: state, calendar: cal)
    }

    @Test(arguments: [(9.0, nil), (10, Nudge.Stage.hint), (14, .hint), (15, .bubble(1)), (24, .bubble(1)), (25, .bubble(2)),
                      (32, .bubble(3)), (36, .bubble(3)), (37, .sticky), (60, .sticky)] as [(Double, Nudge.Stage?)])
    func trackA(min: Double, stage: Nudge.Stage?) { #expect(run(min)?.stage == stage) }

    @Test func resultCarriesKeyForThisIsWork() { #expect(run(15)?.key == "youtube.com") }

    @Test func textbookSiteIsSchool() {
        #expect(Classifier.rule(Classifier.key(bundleId: "", url: "https://achieve.bfwpub.com/courses/ubkof3/e-book"))?.verdict == .on)
    }

    @Test func stickyCapsAt45EvenWhenSlowed() {
        #expect(Nudge.trackA(3.75).sticky <= 45)
        #expect(Nudge.trackA(1).sticky == 37)
    }

    @Test func gentlePushStretchesAndWindowShortens() {
        var gentle = Context(); gentle.push = 2
        #expect(run(20, ctx: gentle)?.stage == .hint)
        #expect(run(30, ctx: gentle)?.stage == .bubble(1))
        var fast = Context(); fast.inWindow = true
        #expect(run(12, ctx: fast)?.stage == .bubble(1))
        var free = Context(); free.freeDay = true
        #expect(run(15, ctx: free)?.stage == .hint)
    }

    @Test(arguments: [(0.5, nil), (1, Nudge.Stage.bubble(1)), (3, .sticky), (9, .sticky), (10, .takeover)] as [(Double, Nudge.Stage?)])
    func trackB(min: Double, stage: Nudge.Stage?) { #expect(run(min, locked: true)?.stage == stage) }

    @Test func fastScaleMinutesBecomeSeconds() {
        var c = Context(); c.scale = 1.0 / 60
        #expect(run(15.0 / 60, ctx: c)?.stage == .bubble(1))
    }

    @Test func quietAfterBedtimeAndNoWorkSilent() {
        var c = Context(); c.bedtimeHour = 14
        #expect(run(30, ctx: c) == nil)
        c.bedtimeHour = 23; c.workLeft = false
        #expect(run(30, ctx: c) == nil)
        c.keyRunway = true
        #expect(run(30, ctx: c) != nil)
    }

    @Test func notOffIsSilent() {
        var s = off(0, 30); s.verdict = .on
        #expect(Nudge.evaluate([s], now: at(30), lockedIn: false, calendar: cal) == nil)
    }

    @Test func snoozeShrinksThenGoneAndResetsDaily() {
        var st = State()
        let r5 = st.snooze(now: at(0), calendar: cal); #expect(r5 == 5)
        #expect(run(3, locked: true, state: st) == nil)
        #expect(run(3, locked: true, state: st, start: 3) != nil)   // 5m later it is back
        let r3 = st.snooze(now: at(10), calendar: cal); #expect(r3 == 3)
        let rnil = st.snooze(now: at(20), calendar: cal); #expect(rnil == nil)
        #expect(st.snoozeLeft(now: at(24 * 60), calendar: cal) == 5)
    }

    @Test func breakCountdownThenOnce() {
        var st = State()
        st.startBreak(minutes: 10, now: at(0))
        #expect(run(8, locked: true, state: st) == nil)
        let n5 = st.breakJustEnded(now: at(5)); #expect(!n5)
        let e10 = st.breakJustEnded(now: at(10)); #expect(e10)
        let n11 = st.breakJustEnded(now: at(11)); #expect(!n11)
    }

    @Test func nearestDeadlineLineSkipsDonePastAndHabits() {
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        func item(_ t: String, _ days: Double, kind: ItemKind = .deadline, done: Bool = false) -> Item {
            var i = Item(kind: kind, title: t, dueAt: now.addingTimeInterval(days * 86_400))
            if done { i.completedAt = now }
            return i
        }
        let items = [item("Past", -1), item("Done", 0.5, done: true), item("SUNY application", 3), item("Essay", 6, kind: .task)]
        #expect(Nudge.nearestDeadline(items, now: now, calendar: cal) == "SUNY application due in 3 days.")
        #expect(Nudge.nearestDeadline([item("Quiz", 1)], now: now, calendar: cal) == "Quiz due tomorrow.")
        #expect(Nudge.nearestDeadline([item("Quiz", 0.2)], now: now, calendar: cal) == "Quiz due today.")
        #expect(Nudge.nearestDeadline([], now: now, calendar: cal) == nil)
    }
}
