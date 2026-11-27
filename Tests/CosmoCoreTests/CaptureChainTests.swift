import Foundation
import Testing
@testable import CosmoCore

@Suite struct CaptureChainTests {
    let now = Date.now
    struct Boom: Error {}
    let item = CaptureLLM.Item(kind: .event, title: "Dentist", whenPhrase: "friday 3pm", estimateMin: 0, isFocus: false)

    @Test func qwenFailsThenAppleModelIsUsed() async {
        let fm = item
        let used = Counter()
        let ps = await CaptureLLM.parse("dentist friday 3pm", now: now,
                                        chain: [({ _ in throw Boom() }, 1), ({ _ in [fm] }, 1)],
                                        onUse: { i in if i == 1 { used.bump() } })
        #expect(ps.map(\.kind) == [.event] && ps[0].title == "Dentist")
        #expect(used.n == 1)
    }

    @Test func qwenWinsWhenItAnswers() async {
        let q = CaptureLLM.Item(kind: .task, title: "Qwen", whenPhrase: "", estimateMin: 0, isFocus: false)
        let ps = await CaptureLLM.parse("x", now: now, chain: [({ _ in [q] }, 1), ({ _ in throw Boom() }, 1)])
        #expect(ps.map(\.title) == ["Qwen"])
    }

    @Test func bothFailFallsBackToRules() async {
        let raw = "buy milk; walk dog"
        let ps = await CaptureLLM.parse(raw, now: now, chain: [({ _ in throw Boom() }, 1), ({ _ in [] }, 1)])
        #expect(ps == RuleParser.parseMany(raw, now: now))
    }

    @Test func slowQwenTimesOutToAppleModel() async {
        let fm = item
        let ps = await CaptureLLM.parse("x", now: now, chain: [({ _ in try await Task.sleep(for: .seconds(5)); return [] }, 0.1),
                                                              ({ _ in [fm] }, 1)])
        #expect(ps.map(\.title) == ["Dentist"])
    }
}

@Suite struct ModelJSONTests {
    struct P: Decodable, Equatable { var items: [CaptureLLM.Item] }

    @Test func extractsJSONAfterThinkBlockAndFence() {
        #expect(ModelJSON.extract("<think>{no}</think>\n```json\n{\"a\":1}\n```") == "{\"a\":1}")
        #expect(ModelJSON.extract("no json here") == nil)
    }

    @Test func lenientItemDecoding() async throws {
        let p = try await ModelJSON.decode(P.self) { #"{"items":[{"kind":"weird","title":"Buy milk"}]}"# }
        #expect(p.items == [.init(kind: .task, title: "Buy milk", whenPhrase: "", estimateMin: 0, isFocus: false)])
    }

    @Test func retriesOnceThenThrows() async {
        let calls = Counter()
        await #expect(throws: ModelJSON.BadOutput.self) {
            try await ModelJSON.decode(P.self) { calls.bump(); return "nope" }
        }
        #expect(calls.n == 2)
        let ok = try? await ModelJSON.decode(P.self) { calls.bump(); return calls.n == 3 ? "bad" : #"{"items":[]}"# }
        #expect(ok?.items == [] && calls.n == 4)
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _n = 0
    var n: Int { lock.withLock { _n } }
    func bump() { lock.withLock { _n += 1 } }
}

@Suite struct AgentStateTests {
    @Test func perJobCountsAndState() throws {
        let store = try Store(path: nil)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(store.agentEnabled(.classifier))
        store.setAgentEnabled(.classifier, false)
        #expect(!store.agentEnabled(.classifier) && store.agentEnabled(.nightly))
        store.recordLLMCall(.capture, now: now, latencyMs: 900)
        store.recordLLMCall(.capture, now: now)
        store.recordLLMCall(.nightly, now: now, error: "bad json")
        #expect(store.llmCallsToday(.capture, now: now) == 2 && store.llmCallsToday(.nightly, now: now) == 1)
        #expect(store.llmCallsToday(.classifier, now: now) == 0)
        #expect(store.llmCallsToday(.capture, now: now.addingTimeInterval(86_400)) == 0)
        #expect(store.agentLastLatencyMs(.capture) == 900 && store.agentLastRun(.nightly) == now)
        #expect(store.agentLastError(.nightly) == "bad json" && store.agentLastError(.capture) == nil)
    }
}
