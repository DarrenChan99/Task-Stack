import Foundation
import Testing
@testable import CosmoCore

@Suite struct RunwaysTests {
    let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Los_Angeles")!; return c }()
    func at(_ day: Int, _ h: Double = 9) -> Date { cal.date(from: DateComponents(year: 2026, month: 11, day: day))!.addingTimeInterval(h * 3600) }
    func dl(_ id: Int64, due: Date, weight: Int = 3) -> Item {
        var i = Item(kind: .deadline, title: "D\(id)", dueAt: due); i.id = id; i.weight = weight; return i
    }

    @Test func fourOverlappingRunwaysGetFourLanes() {
        let r = Runways.build([dl(1, due: at(27)), dl(2, due: at(28)), dl(3, due: at(29)), dl(4, due: at(30))], now: at(20), calendar: cal)
        #expect(Set(r.runways.map(\.colorSlot)) == [0, 1, 2, 3])
        #expect(r.overflow == 0)
    }

    @Test func lanesStayPutAsEarlierRunwaysEnd() {
        let items = [dl(1, due: at(21), weight: 2), dl(2, due: at(28), weight: 2)]    // 1 starts 14, 2 starts 21: overlap on 21
        let before = Runways.build(items, now: at(15), calendar: cal)
        let after = Runways.build(items, now: at(22), calendar: cal)
        #expect(before.runways.first { $0.id == 2 }?.colorSlot == 1)
        #expect(after.runways.map(\.id) == [2] && after.runways[0].colorSlot == 1, "didn't slide into the freed lane")
    }

    @Test func fifthOverlapIsCountedNotDrawn() {
        let items = (1...5).map { dl(Int64($0), due: at(25 + $0)) }
        let r = Runways.build(items, now: at(20), calendar: cal)
        #expect(r.runways.count == 4 && r.overflow == 1)
    }

    @Test func onlyOpenKeyDeadlines() {
        var done = dl(2, due: at(25)); done.completedAt = at(19)
        let r = Runways.build([dl(1, due: at(25), weight: 1), done, dl(3, due: at(25), weight: 2)], now: at(20), calendar: cal)
        #expect(r.runways.map(\.id) == [3])
    }

    @Test func prepStartsTheLaneEarlierAndOpacityRamps() {
        var prep = Item(kind: .task, title: "prep", dueAt: at(10)); prep.id = 9; prep.prepParentId = 1
        let r = Runways.build([dl(1, due: at(28), weight: 2), prep], now: at(20), calendar: cal).runways[0]
        #expect(r.start == cal.startOfDay(for: at(10)))
        #expect(r.opacity(on: r.start) < r.opacity(on: at(20)))
        #expect(r.opacity(on: r.due) == 1)
    }
}
