import Foundation
import Testing
@testable import CosmoCore

/// Final-review findings, each reproduced before its fix.
@Suite struct ReviewFixTests {
    // I2: a generator that ignores cancellation must not hold the capture past its timeout.
    @Test func timeoutIsHardEvenIfGeneratorIgnoresCancellation() async {
        let stubborn: CaptureLLM.Generator = { _ in
            await withCheckedContinuation { c in DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { c.resume() } }
            return [CaptureLLM.Item(kind: .task, title: "late", whenPhrase: "", estimateMin: 0, isFocus: false)]
        }
        let t0 = Date()
        let parsed = await CaptureLLM.parse("buy milk", now: .now, chain: [(stubborn, 0.1)])
        #expect(Date().timeIntervalSince(t0) < 0.8)
        #expect(parsed.first?.title == "Buy milk")
    }

    // I3: one model call at a time, capture first in line.
    @Test func gateSerializesAndPriorityJumpsTheQueue() async throws {
        let gate = AsyncGate()
        let log = Log()
        let holder = Task { try await gate.run { try await Task.sleep(for: .milliseconds(100)); await log.add("first") } }
        try await Task.sleep(for: .milliseconds(20))
        let a = Task { await gate.run { await log.add("a") } }
        try await Task.sleep(for: .milliseconds(20))
        let b = Task { await gate.run(priority: true) { await log.add("b") } }
        try await holder.value
        await a.value
        await b.value
        #expect(await log.items == ["first", "b", "a"])
    }

    // I4: a failed batch goes back on the queue; batches are capped.
    @Test func failedBatchRequeuesAndBatchesAreCapped() async throws {
        let store = try Store(path: nil)
        let c = Classifier()
        for i in 0..<25 { _ = c.classify(key: "site\(i).com", title: "t", cache: [:]) }
        await #expect(throws: (any Error).self) {
            try await c.runBatch(store: store, focus: []) { _, _ in "nope" }
        }
        #expect(c.pending.count == 25)
        let seen = Counter()
        _ = try? await c.runBatch(store: store, focus: []) { _, prompt in
            for _ in 1..<prompt.components(separatedBy: "- key:").count { seen.bump() }
            return #"{"results":[]}"#
        }
        #expect(seen.n == Classifier.maxBatch)
        #expect(c.pending.count == 25 - Classifier.maxBatch)
    }

    // I5: outside Lock in nothing is queued for the model.
    @Test func noQueueOutsideLockIn() {
        let c = Classifier()
        #expect(c.classify(key: "new.com", title: "t", cache: [:], queue: false) == nil)
        #expect(c.pending.isEmpty)
        _ = c.classify(key: "new.com", title: "t", cache: [:])
        #expect(c.pending.count == 1)
    }

    // I6: "This is work" on a distracting site is scoped to that title.
    @Test func titleScopedWorkOnDistractingSite() {
        let c = Classifier()
        let key = Classifier.workKey("youtube.com", title: "MIT 6.006 Lecture 1")
        #expect(key == "youtube.com|MIT 6.006 Lecture 1")
        #expect(Classifier.workKey("figma.com", title: "x") == "figma.com")     // not distracting: whole key
        let cache = [key: Classification(key: key, verdict: .on, category: "Other", source: .user)]
        #expect(c.classify(key: "youtube.com", title: "MIT 6.006 Lecture 1", cache: cache)?.verdict == .on)
        #expect(c.classify(key: "youtube.com", title: "Cat videos", cache: cache)?.verdict == .off)
    }

    // I7: merged segments are capped (so range queries can bound on start), and old activity is pruned.
    @Test func segmentsCappedBoundedAndPruned() throws {
        let store = try Store(path: nil)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        for i in 0..<(Int(Store.maxSegment / 15) + 10) {
            let a = t0.addingTimeInterval(Double(i) * 15)
            try store.logActivity(ActivitySegment(start: a, end: a.addingTimeInterval(15), app: "X", bundleId: "x"))
        }
        let all = try store.segments(from: t0, to: t0.addingTimeInterval(86_400))
        #expect(all.count == 2)
        #expect(all.allSatisfy { $0.seconds <= Store.maxSegment })
        try store.pruneActivity(before: t0.addingTimeInterval(Store.maxSegment + 60))
        #expect(try store.segments(from: t0, to: t0.addingTimeInterval(86_400)).count == 1)
    }
}

private actor Log {
    var items: [String] = []
    func add(_ s: String) { items.append(s) }
}
