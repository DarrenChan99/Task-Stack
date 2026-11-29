import Foundation
import GRDB

/// Swapping Macs: a copy of the database in a synced folder (iCloud Drive by default) plus who wrote it and when.
/// The other Mac offers to load it when it's newer than what that Mac last wrote or loaded. Last writer wins.
public enum Snapshot {
    public struct Meta: Codable, Equatable, Sendable {
        public var mac: String       // "MacBook Air"
        public var macId: String     // stable per Mac (UserDefaults UUID)
        public var at: Date
    }

    public enum Failure: Error { case newerSchema }

    public static let defaultFolder = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Cosmo")
    static func db(_ folder: URL) -> URL { folder.appending(path: "cosmo.sqlite") }
    static func meta(_ folder: URL) -> URL { folder.appending(path: "meta.json") }

    /// Online backup to a temp file, swapped in, then meta.json: a reader never sees meta for a half-written copy.
    public static func write(store: Store, folder: URL, mac: String, macId: String, now: Date = .now) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let tmp = folder.appending(path: "cosmo.sqlite.tmp")
        try? fm.removeItem(at: tmp)
        let copy = try DatabaseQueue(path: tmp.path)
        try store.db.backup(to: copy)
        try copy.close()
        if fm.fileExists(atPath: db(folder).path) { _ = try fm.replaceItemAt(db(folder), withItemAt: tmp) }
        else { try fm.moveItem(at: tmp, to: db(folder)) }
        try JSONEncoder().encode(Meta(mac: mac, macId: macId, at: now)).write(to: meta(folder), options: .atomic)
    }

    /// The folder's snapshot when another Mac wrote it after `since` (this Mac's last write or load) and it's on disk.
    public static func newer(folder: URL, macId: String, since: Date) -> Meta? {
        try? FileManager.default.startDownloadingUbiquitousItem(at: meta(folder))     // iCloud may have evicted them
        try? FileManager.default.startDownloadingUbiquitousItem(at: db(folder))
        guard let data = try? Data(contentsOf: meta(folder)), let m = try? JSONDecoder().decode(Meta.self, from: data),
              m.macId != macId, m.at > since, FileManager.default.fileExists(atPath: db(folder).path) else { return nil }
        return m
    }

    /// Keeps the local data at `backup`, then copies the snapshot into the live database (observers refresh) and runs
    /// any migrations it predates. Refuses a snapshot from a newer Cosmo.
    public static func restore(into store: Store, folder: URL, backup: URL) throws {
        var config = Configuration()
        config.readonly = true
        let src = try DatabaseQueue(path: db(folder).path, configuration: config)
        defer { try? src.close() }
        guard try !src.read({ try Store.migrator.hasBeenSuperseded($0) }) else { throw Failure.newerSchema }
        try? FileManager.default.removeItem(at: backup)
        let keep = try DatabaseQueue(path: backup.path)
        try store.db.backup(to: keep)
        try keep.close()
        try src.backup(to: store.db)
        try Store.migrator.migrate(store.db)
    }
}
