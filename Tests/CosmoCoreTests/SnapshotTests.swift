import Foundation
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
        try Snapshot.write(store: a, folder: sync, mac: "MacBook Air", macId: "A", now: t)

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

    @Test func missingFolderOrMetaIsQuiet() throws {
        let nowhere = FileManager.default.temporaryDirectory.appending(path: "cosmo-none-\(UUID().uuidString)")
        #expect(Snapshot.newer(folder: nowhere, macId: "B", since: .distantPast) == nil)
    }
}
