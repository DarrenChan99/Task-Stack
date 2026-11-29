import Foundation
import GRDB
import Testing
@testable import CosmoCore

@Suite struct MigrationTests {
    @Test func v5DropsOpenPrepAndTurnsCalendarDeadlinesIntoDeadlines() throws {
        let q = try DatabaseQueue()
        try Store.migrator.migrate(q, upTo: "v4-calendar")
        try q.write { db in
            func add(_ title: String, est: Int = 15, prep: Int64? = nil, cal: String? = nil, done: Bool = false) throws {
                try db.execute(sql: """
                    INSERT INTO item(kind, title, estimateMin, createdAt, prepParentId, calendarEventId, completedAt)
                    VALUES ('task', ?, ?, ?, ?, ?, ?)
                    """, arguments: [title, est, Date(), prep, cal, done ? Date() : nil])
            }
            try add("Driving Test", est: 60, cal: "e1")              // 1: model verdict deadline
            try add("APUSH Quiz: Ch 19-20", est: 95, cal: "e2")      // 2: verdict task, but a quiz
            try add("Judging Practice (Online)", est: 60, cal: "e3") // 3: stays a task
            try add("Review 10 practice problems", est: 30, prep: 1) // 4: open prep → gone
            try add("Old prep", est: 30, prep: 1, done: true)        // 5: done prep stays for Stats
            try add("Buy milk")                                      // 6: default estimate
            for (k, v) in [("driving test", "deadline"), ("apush quiz ch", "task"), ("judging practice online", "task")] {
                try db.execute(sql: "INSERT INTO calendarVerdict VALUES (?, ?, 'model', 0.9, ?)", arguments: [k, v, Date()])
            }
        }
        try Store.migrator.migrate(q)
        let items = try q.read { try Item.fetchAll($0).sorted { $0.id! < $1.id! } }
        #expect(items.map(\.kind) == [.deadline, .deadline, .task, .task, .task, .task])
        #expect(items[0].weight == 1 && items[1].weight == 1 && items[2].weight == 0)
        #expect(items[3].deletedAt != nil && items[4].deletedAt == nil)
        #expect(items[0].estimateSource == .user && items[5].estimateSource == .default)
    }
}
