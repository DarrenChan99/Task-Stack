import AppKit
import CosmoCore

/// Swapping Macs (Snapshot): check for a newer copy from the other Mac at launch and on wake; write ours on sleep, quit
/// and hourly, but only after that check and only when something changed (an idle Mac never overwrites newer work).
/// Off for `-db` scratch databases unless `-syncFolder PATH` is given; `-syncMacId X` fakes a second Mac.
final class SyncController {
    private let store: Store
    private let folder: URL?
    private let backup: URL
    private let defaults = UserDefaults.standard
    private let sinceKey: String
    private var checked = false
    private var changesAtSync = -1
    private var timer: Timer?
    /// The other Mac runs a newer Cosmo: don't write until this one is updated (its data would go backwards).
    private var blocked = false

    init(store: Store, dbPath: String?) {
        self.store = store
        let dir = URL.applicationSupportDirectory.appending(path: "Cosmo")
        backup = dbPath.map { URL(filePath: $0 + ".before-sync") } ?? dir.appending(path: "cosmo.before-sync.sqlite")
        sinceKey = "syncSince." + (dbPath ?? "default")
        if let f = defaults.string(forKey: "syncFolder") { folder = URL(filePath: f) }
        else if dbPath == nil, FileManager.default.fileExists(atPath: Snapshot.defaultFolder.deletingLastPathComponent().path) {
            folder = Snapshot.defaultFolder
        } else { folder = nil }
    }

    private var macId: String {
        if let id = defaults.string(forKey: "syncMacId") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "syncMacId")
        return id
    }

    private var since: Date {
        get { Date(timeIntervalSince1970: defaults.double(forKey: sinceKey)) }
        set { defaults.set(newValue.timeIntervalSince1970, forKey: sinceKey) }
    }

    private var changes: Int { (try? store.db.read { $0.totalChangesCount }) ?? 0 }

    func start() {
        guard folder != nil else { return }
        let nc = NSWorkspace.shared.notificationCenter
        _ = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.check() }
        _ = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.write() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in self?.write() }
        check()
    }

    /// "Load newer data from MacBook Air (2h ago)?" Yes keeps this Mac's data aside and loads theirs; either way it's
    /// answered until they write again.
    func check() {
        guard let folder else { return }
        defer { checked = true; if changesAtSync < 0 { changesAtSync = changes } }
        guard let m = Snapshot.newer(folder: folder, macId: macId, since: since) else { return }
        let alert = NSAlert()
        alert.messageText = "Load newer data from \(m.mac) (\(m.at.formatted(.relative(presentation: .named))))?"
        alert.informativeText = "This Mac's current data is kept aside first. Not now keeps working with this Mac's data; "
            + "whichever Mac saves last wins."
        alert.addButton(withTitle: "Load")
        alert.addButton(withTitle: "Not now")
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { since = m.at; return }
        do {
            try Snapshot.restore(into: store, folder: folder, backup: backup)
            since = m.at
            changesAtSync = changes
        } catch Snapshot.Failure.newerSchema {
            blocked = true
            let a = NSAlert()
            a.messageText = "\(m.mac) has a newer Cosmo"
            a.informativeText = "Update Cosmo on this Mac to load that data. Until then this Mac won't sync, so nothing is overwritten."
            a.runModal()
        } catch {
            NSAlert(error: error).runModal()      // half-synced copy etc.: asked again next check
        }
    }

    func write() {
        guard let folder, checked, !blocked, changes != changesAtSync else { return }
        do {
            let now = Date.now
            try Snapshot.write(store: store, folder: folder, mac: Host.current().localizedName ?? "Mac", macId: macId,
                               since: since, now: now)
            since = now
            changesAtSync = changes
        } catch Snapshot.Failure.behind {
            check()                               // the other Mac saved meanwhile: offer theirs, never overwrite it
        } catch Snapshot.Failure.empty {
        } catch {
            NSLog("Cosmo snapshot failed: \(error)")
        }
    }
}
