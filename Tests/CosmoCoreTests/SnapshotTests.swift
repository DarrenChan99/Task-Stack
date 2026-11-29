import Foundation
import GRDB
import Testing
@testable import CosmoCore

@Suite struct SnapshotTests {
    func tempDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appending(path: "cosmo-snap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    @Test func writeThenNewerFromOtherMacThenRestore() throws {
        let sync = try tempDir(), local = try tempDir()
        let a = try Store(path: nil)
        var sat = Item(kind: .deadline, title: "SAT", estimateMin: 0, weight: 3)
        try a.insert(&sat)
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        try Snapshot.write(store: a, folder: sync, mac: "MacBook Air", macId: "A", since: .distantPast, now: t)

        #expect(Snapshot.newer(folder: sync, macId: "A", since: .distantPast) == nil, "my own snapshot isn't news")
        #expect(Snapshot.newer(folder: sync, macId: "B", since: t) == nil, "not newer than what B already has")
        let meta = try #require(Snapshot.newer(folder: sync, macId: "B", since: t.addingTimeInterval(-60)))
        #expect(meta.mac == "MacBook Air" && meta.at == t)

        let bPath = local.appending(path: "cosmo.sqlite")
        let b = try Store(path: bPath.path)
        var old = Item(kind: .task, title: "B only")
        try b.insert(&old)
        let backup = local.appending(path: "cosmo.before-sync.sqlite")
        try Snapshot.restore(into: b, folder: sync, backup: backup)
        #expect(try b.activeItems().map(\.title) == ["SAT"])
        #expect(try Store(path: backup.path).activeItems().map(\.title) == ["B only"], "local data kept aside first")
    }

    func storeWithItem(_ title: String) throws -> Store {
        let s = try Store(path: nil)
        var i = Item(kind: .task, title: title)
        try s.insert(&i)
        return s
    }

    @Test func writeRefusesToOverwriteTheOtherMacsNewerCopyOrAnEmptyDatabase() throws {
        let sync = try tempDir()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        try Snapshot.write(store: try storeWithItem("A's day"), folder: sync, mac: "A", macId: "A", since: .distantPast, now: t)
        #expect(throws: Snapshot.Failure.behind) {
            try Snapshot.write(store: try storeWithItem("B stale"), folder: sync, mac: "B", macId: "B", since: t.addingTimeInterval(-60),
                               now: t.addingTimeInterval(3600))
        }
        #expect(throws: Snapshot.Failure.empty) {
            try Snapshot.write(store: try Store(path: nil), folder: sync, mac: "B", macId: "B", since: t, now: t.addingTimeInterval(3600))
        }
        try Snapshot.write(store: try storeWithItem("B after seeing A"), folder: sync, mac: "B", macId: "B", since: t,
                           now: t.addingTimeInterval(3600))
        #expect(Snapshot.newer(folder: sync, macId: "A", since: t)?.mac == "B")
    }

    @Test func metaAheadOfItsDatabaseIsNotOfferedYet() throws {
        let sync = try tempDir()
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        try Snapshot.write(store: try storeWithItem("x"), folder: sync, mac: "A", macId: "A", since: .distantPast, now: t)
        // iCloud delivered A's next meta.json before its database
        let later = Snapshot.Meta(mac: "A", macId: "A", at: t.addingTimeInterval(3600))
        try JSONEncoder().encode(later).write(to: sync.appending(path: "meta.json"))
        #expect(Snapshot.newer(folder: sync, macId: "B", since: t) == nil)
    }

    @Test func restoreTellsObserversSoTheUIReloads() async throws {
        let sync = try tempDir()
        try Snapshot.write(store: try storeWithItem("SAT"), folder: sync, mac: "A", macId: "A", since: .distantPast)
        let b = try storeWithItem("B only")
        let titles = ValueObservation.tracking { try Item.fetchAll($0).map(\.title) }.values(in: b.db)
        var it = titles.makeAsyncIterator()
        #expect(try await it.next() == ["B only"])
        try Snapshot.restore(into: b, folder: sync, backup: try tempDir().appending(path: "keep.sqlite"))
        #expect(try await it.next() == ["SAT"])
    }

    @Test func missingFolderOrMetaIsQuiet() throws {
        let nowhere = FileManager.default.temporaryDirectory.appending(path: "cosmo-none-\(UUID().uuidString)")
        #expect(Snapshot.newer(folder: nowhere, macId: "B", since: .distantPast) == nil)
    }
}
