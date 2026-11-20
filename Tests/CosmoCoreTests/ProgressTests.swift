import Foundation
import Testing
@testable import CosmoCore

@Suite struct ProgressTests {
    func item(_ id: Int64, _ est: Int, focus: Bool = false, done: Bool = false, kind: ItemKind = .task) -> Item {
        var i = Item(kind: kind, title: "#\(id)", isFocus: focus, estimateMin: est, createdAt: .distantPast)
        i.id = id
        i.completedAt = done ? .distantPast : nil
        return i
    }

    @Test func segmentsSizedByEstimate() {
        let g = TodayGroups(focus: [item(1, 90, focus: true)], tasks: [item(2, 10, done: true), item(3, 0, kind: .reminder)],
                            habits: [item(4, 15, kind: .habit)], comingUp: [item(5, 60)])
        let p = Progress.make(g, checkedHabits: [4])
        #expect(p.segments.map(\.weight) == [90, 10, 5, 15], "zero estimates get a 5m sliver; coming up is excluded")
        #expect(p.segments.map(\.done) == [false, true, false, true])
        #expect(p.segments.map(\.isFocus) == [true, false, false, false])
        #expect(p.done == 2)
        #expect(p.total == 4)
        #expect(p.percent == 50)
    }

    @Test func emptyDay() {
        let p = Progress.make(TodayGroups(), checkedHabits: [])
        #expect(p.total == 0)
        #expect(p.percent == 0)
    }
}
