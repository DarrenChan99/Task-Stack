import Foundation

/// "N of M done" plus the segmented bar: one segment per item, width by estimate.
public struct Progress: Equatable, Sendable {
    public struct Segment: Equatable, Sendable {
        public var id: Int64?
        public var weight: Int
        public var done: Bool
        public var isFocus: Bool
    }

    public var segments: [Segment]
    public var done: Int { segments.filter(\.done).count }
    public var total: Int { segments.count }
    public var percent: Int { total == 0 ? 0 : Int((Double(done) / Double(total) * 100).rounded()) }

    public static let minWeight = 5

    public static func make(_ g: TodayGroups, checkedHabits: Set<Int64>) -> Progress {
        let items = g.prep + g.focus + g.tasks + g.habits
        return Progress(segments: items.map { i in
            Segment(id: i.id, weight: max(i.estimateMin, minWeight),
                    done: i.kind == .habit ? checkedHabits.contains(i.id ?? -1) : i.completedAt != nil,
                    isFocus: i.isFocus)
        })
    }
}
