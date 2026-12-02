import Foundation
import Testing
@testable import CosmoCore

@Suite struct EstimateLearnerTests {
    /// n tasks estimated `from` (by the model) that the user changed to `to`.
    func store(_ edits: [(Int, Int)], source: EstimateSource = .ai) throws -> Store {
        let s = try Store(path: nil)
        for (n, (from, to)) in edits.enumerated() {
            var i = Item(kind: .task, title: "Task \(n)", estimateMin: from, estimateSource: source)
            try s.insert(&i)
            try s.edit(i, title: i.title, due: nil, estimate: to, key: false)
        }
        return s
    }

    @Test func threeDoublingsGiveFactorTwo() throws {
        let s = try store(Array(repeating: (30, 60), count: 3))
        #expect(EstimateLearner.factor(s) == 2)
        #expect(EstimateLearner.examples(s).count == 3)
        #expect(EstimateLearner.examples(s)[0].contains("30m") && EstimateLearner.examples(s)[0].contains("60m"))
    }

    @Test func fewerThanThreeEditsIsOne() throws {
        #expect(EstimateLearner.factor(try store([(30, 60), (30, 60)])) == 1)
    }

    @Test func clampedToHalfAndThree() throws {
        #expect(EstimateLearner.factor(try store(Array(repeating: (20, 240), count: 3))) == 3)
        #expect(EstimateLearner.factor(try store(Array(repeating: (120, 15), count: 3))) == 0.5)
    }

    @Test func theUsersOwnNumbersDontCount() throws {
        #expect(EstimateLearner.factor(try store(Array(repeating: (30, 60), count: 3), source: .user)) == 1)
    }

    @Test func captureScalesTheDefaultEstimate() throws {
        let s = try store(Array(repeating: (30, 60), count: 3), source: .default)
        let (items, _) = try CaptureService(store: s).capture("buy milk")
        #expect(items[0].estimateMin == RuleParser.defaultTaskEstimate * 2 && items[0].estimateSource == .default)
    }

    /// Once guesses are scaled, a user who keeps the scaled number is agreeing with the factor, not saying "1×".
    @Test func factorSettlesInsteadOfMeasuringItself() throws {
        let s = try store(Array(repeating: (30, 60), count: 3))
        for n in 0..<3 {
            var i = Item(kind: .task, title: "Scaled \(n)", estimateMin: 60, estimateSource: .ai)   // 30 × factor 2
            try s.insert(&i)
            try s.edit(i, title: i.title, due: nil, estimate: 60, key: false)
        }
        #expect(EstimateLearner.factor(s) == 2)
    }

    @Test func modelAndDefaultGuessesLearnSeparately() throws {
        let s = try store(Array(repeating: (30, 60), count: 3))
        #expect(EstimateLearner.factor(s, source: .ai) == 2 && EstimateLearner.factor(s, source: .default) == 1)
    }
}
