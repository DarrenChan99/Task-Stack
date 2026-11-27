import Foundation
import Testing
@testable import CosmoCore

@Suite struct DriftDetectorTests {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    func at(_ min: Double) -> Date { t0.addingTimeInterval(min * 60) }
    func seg(_ a: Double, _ b: Double, _ v: Verdict, _ app: String = "Safari") -> ActivitySegment {
        ActivitySegment(start: at(a), end: at(b), app: app, bundleId: "x.\(app)", url: v == .off ? "https://youtube.com" : nil,
                        category: v == .off ? "YouTube" : "Code", verdict: v)
    }

    @Test func tenContinuousMinutesTriggers() {
        let d = DriftDetector.evaluate([seg(0, 10, .off)], now: at(10), lockedIn: true)
        #expect(d == .init(label: "YouTube", minutes: 10, key: "youtube.com"))
        #expect(DriftDetector.evaluate([seg(0, 9.5, .off)], now: at(9.5), lockedIn: true) == nil)
    }

    @Test func quickSwitchesDontResetTheStreak() {
        let segs = [seg(0, 5, .off), seg(5, 5.25, .on, "Xcode"), seg(5.25, 10.5, .off)]
        #expect(DriftDetector.evaluate(segs, now: at(10.5), lockedIn: true) != nil)
    }

    @Test func longSwitchBreaksTheStreak() {
        let segs = [seg(0, 5, .off), seg(5, 7, .on, "Xcode"), seg(7, 15, .off)]
        #expect(DriftDetector.evaluate(segs, now: at(15), lockedIn: true) == nil)   // streak 8, total 13
    }

    @Test func twentyOffTaskMinutesWithinThirtyTriggers() {
        let segs = [seg(0, 8, .off), seg(8, 10, .on, "Xcode"), seg(10, 18, .off), seg(18, 20, .on, "Xcode"), seg(20, 25, .off)]
        let d = DriftDetector.evaluate(segs, now: at(25), lockedIn: true)
        #expect(d?.minutes == 21)
    }

    @Test func lockInOffNeverTriggers() {
        #expect(DriftDetector.evaluate([seg(0, 40, .off)], now: at(40), lockedIn: false) == nil)
    }

    @Test func backOnTaskDoesNotTrigger() {
        #expect(DriftDetector.evaluate([seg(0, 20, .off), seg(20, 22, .on, "Xcode")], now: at(22), lockedIn: true) == nil)
    }

    @Test func debugScaleShrinksThresholds() {
        let r = DriftDetector.Rules(scale: 30.0 / 600)     // 10 min → 30 s
        #expect(DriftDetector.evaluate([seg(0, 0.55, .off)], now: at(0.55), lockedIn: true, rules: r) != nil)
    }
}

@Suite struct ClassifierTests {
    func c(_ key: String, _ v: Verdict, _ src: Classification.Source, _ cat: String = "X") -> Classification {
        Classification(key: key, verdict: v, category: cat, source: src)
    }

    @Test func userBeatsCachedListBeatsRulesBeatModel() {
        let cl = Classifier()
        let cache = ["youtube.com": c("youtube.com", .on, .user, "School"), "github.com": c("github.com", .off, .list),
                     "reddit.com": c("reddit.com", .on, .model)]
        #expect(cl.classify(key: "youtube.com", title: "", cache: cache)! == (Verdict.on, "School"))
        #expect(cl.classify(key: "github.com", title: "", cache: cache)!.verdict == .off)
        #expect(cl.classify(key: "reddit.com", title: "", cache: cache)!.verdict == .off)     // rule beats a model guess
        #expect(cl.classify(key: "com.apple.dt.Xcode", title: "", cache: [:])! == (Verdict.on, "Code"))
    }

    @Test func modelCacheAnswersUnknownKeys() {
        #expect(Classifier().classify(key: "foo.com", title: "", cache: ["foo.com": c("foo.com", .off, .model)])!.verdict == .off)
    }

    @Test func unknownsQueueOnceAndAreNotRequeued() {
        let cl = Classifier()
        #expect(cl.classify(key: "foo.com", title: "Foo", cache: [:]) == nil)
        #expect(cl.classify(key: "foo.com", title: "Foo 2", cache: [:]) == nil)
        #expect(cl.drain() == ["foo.com": "Foo"])
        _ = cl.classify(key: "foo.com", title: "Foo", cache: [:])
        #expect(cl.pending.isEmpty)
    }

    @Test func keysAndParentDomainRules() {
        #expect(Classifier.key(bundleId: "com.apple.Safari", url: "https://www.youtube.com/watch?v=1") == "youtube.com")
        #expect(Classifier.key(bundleId: "com.apple.Safari", url: nil) == "com.apple.Safari")
        #expect(Classifier.key(bundleId: "b", url: "m.reddit.com/r/x") == "reddit.com")
        #expect(Classifier.rule("music.youtube.com")?.verdict == .off)
        #expect(Classifier.rule("school.instructure.com")?.category == "School")
    }

    @Test func batchCachesModelAnswersAndRelabelsSegments() async throws {
        let store = try Store(path: nil)
        let now = Date.now
        try store.logActivity(ActivitySegment(start: now.addingTimeInterval(-60), end: now, app: "Safari", bundleId: "com.apple.Safari",
                                              url: "https://foo.com"))
        let cl = Classifier()
        _ = cl.classify(key: "foo.com", title: "Foo", cache: [:])
        let n = try await cl.runBatch(store: store, focus: ["Essay"], now: now) { _, prompt in
            #expect(prompt.contains("foo.com") && prompt.contains("Essay"))
            return #"{"results":[{"key":"foo.com","verdict":"off","category":"Shopping"},{"key":"bogus","verdict":"on","category":"X"}]}"#
        }
        #expect(n == 1)
        #expect(try store.classifications()["foo.com"]?.source == .model)
        #expect(try store.segments(from: now.addingTimeInterval(-120), to: now.addingTimeInterval(1)).first?.verdict == .off)
    }

    @Test func badJSONTwiceWritesNothing() async throws {
        let store = try Store(path: nil)
        let cl = Classifier()
        _ = cl.classify(key: "foo.com", title: "Foo", cache: [:])
        await #expect(throws: ModelJSON.BadOutput.self) { try await cl.runBatch(store: store, focus: []) { _, _ in "nah" } }
        #expect(try store.classifications().isEmpty)
    }
}

@Suite struct LockInTests {
    let cal = Calendar(identifier: .gregorian)
    var tuesday6pm: Date { cal.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 18))! }
    let sched = [LockInSchedule(weekdays: "23456", startMin: 1050, endMin: 1290)]

    @Test func scheduleWindowTurnsItOn() {
        #expect(LockIn.isOn(manual: false, offUntil: nil, schedules: sched, now: tuesday6pm, calendar: cal))
        #expect(!LockIn.isOn(manual: false, offUntil: nil, schedules: sched, now: tuesday6pm.addingTimeInterval(4 * 3600), calendar: cal))
        #expect(!LockIn.isOn(manual: false, offUntil: nil, schedules: sched, now: tuesday6pm.addingTimeInterval(4 * 86400), calendar: cal))   // Saturday
    }

    @Test func switchedOffStaysOffUntilWindowEnds() {
        let end = LockIn.windowEnd(schedules: sched, now: tuesday6pm, calendar: cal)!
        #expect(cal.component(.hour, from: end) == 21)
        #expect(!LockIn.isOn(manual: false, offUntil: end, schedules: sched, now: tuesday6pm.addingTimeInterval(3600), calendar: cal))
        #expect(LockIn.isOn(manual: true, offUntil: end, schedules: [], now: tuesday6pm, calendar: cal))
    }

    @Test func defaultScheduleSeededAndActivityMerges() throws {
        let store = try Store(path: nil)
        #expect(try store.lockInSchedules().map(\.startMin) == [1050])
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        var s = ActivitySegment(start: t, end: t.addingTimeInterval(15), app: "Xcode", bundleId: "com.apple.dt.Xcode", title: "A")
        try store.logActivity(s)
        s.start = t.addingTimeInterval(15); s.end = t.addingTimeInterval(30)
        try store.logActivity(s)
        s.title = "B"; s.start = t.addingTimeInterval(30); s.end = t.addingTimeInterval(45)
        try store.logActivity(s)
        let all = try store.segments(from: t, to: t.addingTimeInterval(60))
        #expect(all.map(\.seconds) == [30, 15])
    }
}
