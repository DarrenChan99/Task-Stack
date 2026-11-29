import Foundation
import Testing
@testable import CosmoCore

@Suite struct CaptureLLMTests {
    let now = Date.now
    let cal = Calendar.current
    func hm(_ d: Date?) -> [Int] { d.map { [cal.component(.hour, from: $0), cal.component(.minute, from: $0)] } ?? [] }
    struct Boom: Error {}

    @Test func mapsModelItemsAndResolvesDatesWithRuleParser() {
        let ps = CaptureLLM.map([
            .init(kind: .event, title: "dentist", whenPhrase: "friday 3pm", estimateMin: 0, isFocus: false),
            .init(kind: .task, title: "Finish essay", whenPhrase: "by thursday", estimateMin: 90, isFocus: true),
            .init(kind: .habit, title: "Gym", whenPhrase: "every day at 7", estimateMin: 0, isFocus: false),
            .init(kind: .reminder, title: "Call mom", whenPhrase: "", estimateMin: 0, isFocus: false),
        ], raw: "raw", now: now)
        #expect(ps.map(\.kind) == [.event, .task, .habit, .reminder])
        #expect(ps.map(\.title) == ["Dentist", "Finish essay", "Gym", "Call mom"])
        #expect(hm(ps[0].dueAt) == [15, 0])
        #expect(ps[0].estimateMin == 60)                         // event default length
        #expect(ps[1].estimateMin == 90 && ps[1].isFocus)
        #expect(ps[2].habitRule == "1234567@07:00" && ps[2].dueAt == nil)
        #expect(ps[3].dueAt == nil && ps[3].estimateMin == 0)
        #expect(ps.allSatisfy { $0.notes == "raw" })
    }

    @Test func timedCallTheModelCalledATaskBecomesAnEvent() {
        let p = CaptureLLM.map([.init(kind: .task, title: "Call with the recruiter", whenPhrase: "thursday 2pm", estimateMin: 0, isFocus: false),
                                .init(kind: .task, title: "Submit form", whenPhrase: "friday 3pm", estimateMin: 0, isFocus: false)],
                               raw: "", now: now)
        #expect(p.map(\.kind) == [.event, .task])
    }

    @Test func bigDeadlinesKeepWeightAndContext() {
        let p = CaptureLLM.map([.init(kind: .deadline, title: "SAT", whenPhrase: "Dec 5", estimateMin: 0, isFocus: false,
                                      weight: 3, context: "weak at math"),
                                .init(kind: .task, title: "Physics quiz", whenPhrase: "friday", estimateMin: 0, isFocus: false)],
                               raw: "", now: now)
        #expect(p.map(\.kind) == [.deadline, .deadline])                    // a quiz the model called a task is still a deadline
        #expect(p[0].weight == 3 && p[0].context == "weak at math" && !p[0].isFocus)
        #expect(p[1].weight == 1)                                            // deadlines are at least normal
        #expect(p[0].item.weight == 3 && p[0].item.context == "weak at math")
    }

    @Test func saidEstimatesAreTheUsers() {
        let p = CaptureLLM.map([.init(kind: .task, title: "Essay", whenPhrase: "", estimateMin: 90, isFocus: false),
                                .init(kind: .task, title: "Milk", whenPhrase: "", estimateMin: 0, isFocus: false)], raw: "", now: now)
        #expect(p.map(\.item.estimateSource) == [.user, .default])
    }

    @Test func habitWithoutRuleDefaultsToDaily() {
        let p = CaptureLLM.map([.init(kind: .habit, title: "stretch", whenPhrase: "", estimateMin: 10, isFocus: false)], raw: "", now: now)
        #expect(p[0].habitRule == "1234567")
    }

    @Test func emptyModelResultFallsBackToRules() async {
        let raw = "buy milk; walk dog"
        let ps = await CaptureLLM.parse(raw, now: now, generate: { _ in [] })
        #expect(ps == RuleParser.parseMany(raw, now: now))
    }

    @Test func modelErrorFallsBackToRules() async {
        let raw = "dentist friday 3pm and finish essay by thursday"
        let ps = await CaptureLLM.parse(raw, now: now, generate: { _ in throw Boom() })
        #expect(ps == RuleParser.parseMany(raw, now: now))
    }

    @Test func slowModelTimesOutToRules() async {
        let raw = "buy milk"
        let clock = ContinuousClock()
        let start = clock.now
        let ps = await CaptureLLM.parse(raw, now: now, timeout: 0.2, generate: { _ in
            try await Task.sleep(for: .seconds(5))
            return [.init(kind: .event, title: "late", whenPhrase: "", estimateMin: 0, isFocus: false)]
        })
        #expect(ps.map(\.title) == ["Buy milk"])
        #expect(clock.now - start < .seconds(2))
    }
}
