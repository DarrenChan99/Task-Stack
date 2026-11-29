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

    public enum Failure: Error {
        case newerSchema
        /// The other Mac wrote after this one last looked: check (and offer it) before writing.
        case behind
        /// Nothing here yet (a fresh Mac): never overwrite real data with an empty database.
        case empty
    }

    public static let defaultFolder = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs/Cosmo")
    static func db(_ folder: URL) -> URL { folder.appending(path: "cosmo.sqlite") }
    static func meta(_ folder: URL) -> URL { folder.appending(path: "meta.json") }

    /// Online backup to a temp file (stamped with `now`), swapped in, then meta.json. Refuses when the folder holds the
    /// other Mac's copy from after `since`, even one whose database hasn't arrived yet, and when there are no items.
    public static func write(store: Store, folder: URL, mac: String, macId: String, since: Date, now: Date = .now) throws {
        if let m = readMeta(folder), m.macId != macId, m.at > since { throw Failure.behind }
        guard try store.db.read({ try Item.fetchCount($0) }) > 0 else { throw Failure.empty }
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let tmp = folder.appending(path: "cosmo.sqlite.tmp")
        try? fm.removeItem(at: tmp)
        let copy = try DatabaseQueue(path: tmp.path)
        try store.db.backup(to: copy)
        try copy.write { try $0.execute(sql: "INSERT INTO setting(key, value) VALUES ('snapshotAt', ?) "
                                            + "ON CONFLICT(key) DO UPDATE SET value = excluded.value", arguments: [String(now.timeIntervalSince1970)]) }
        try copy.close()
        if fm.fileExists(atPath: db(folder).path) { _ = try fm.replaceItemAt(db(folder), withItemAt: tmp) }
        else { try fm.moveItem(at: tmp, to: db(folder)) }
        try JSONEncoder().encode(Meta(mac: mac, macId: macId, at: now)).write(to: meta(folder), options: .atomic)
    }

    static func readMeta(_ folder: URL) -> Meta? {
        try? FileManager.default.startDownloadingUbiquitousItem(at: meta(folder))     // iCloud may have evicted it
        return (try? Data(contentsOf: meta(folder))).flatMap { try? JSONDecoder().decode(Meta.self, from: $0) }
    }

    /// The folder's snapshot when another Mac wrote it after `since` (this Mac's last write or load) and the database
    /// that meta.json describes has arrived too (its stamp matches; iCloud syncs the two files separately).
    public static func newer(folder: URL, macId: String, since: Date) -> Meta? {
        try? FileManager.default.startDownloadingUbiquitousItem(at: db(folder))
        guard let m = readMeta(folder), m.macId != macId, m.at > since,
              FileManager.default.fileExists(atPath: db(folder).path) else { return nil }
        var config = Configuration()
        config.readonly = true
        guard let q = try? DatabaseQueue(path: db(folder).path, configuration: config) else { return nil }
        defer { try? q.close() }
        let stamp = try? q.read { try String.fetchOne($0, sql: "SELECT value FROM setting WHERE key = 'snapshotAt'") }
        guard let stamp, let t = Double(stamp), abs(t - m.at.timeIntervalSince1970) < 0.001 else { return nil }
        return m
    }

    /// Keeps the local data at `backup`, then copies the snapshot into the live database, runs any migrations it
    /// predates and tells observers everything changed (backup alone doesn't). Refuses a snapshot from a newer Cosmo.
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
        try store.db.write { try $0.notifyChanges(in: .fullDatabase) }
    }
}
