import AppKit

/// Debug launch arguments (`open build/Cosmo.app --args -fast YES`):
/// -fast YES        nag timings in seconds instead of minutes
/// -db PATH         use a scratch database instead of ~/Library/Application Support/Cosmo/cosmo.sqlite
/// -seed YES        insert sample items
/// -openPanel YES   open the panel at launch
/// -captureText S  open the capture pill in typing mode with S
/// -snapshotTakeover PATH  same, for the first takeover/decision card
/// -snapshot PATH   render the open panel to a PNG and quit (for checking layout without screen access)
enum Debug {
    static var fast: Bool { UserDefaults.standard.bool(forKey: "fast") }

    static func snapshotIfRequested(_ window: NSWindow, key: String = "snapshot") {
        guard let path = UserDefaults.standard.string(forKey: key) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            guard let view = window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            NSApp.terminate(nil)
        }
    }
}
