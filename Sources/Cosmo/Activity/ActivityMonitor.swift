import AppKit
import ApplicationServices
import IOKit.pwr_mgt
import CosmoCore

/// Front app + window title (Accessibility) + browser address (AppleScript) on every app switch and every 5s
/// (catches tab and window switches inside one app). Display-agnostic: the front app is the one you're using on any screen.
/// Each sample closes the stretch since the last one; the store merges identical consecutive samples.
final class ActivityMonitor {
    struct Sample: Equatable {
        var app: String
        var bundleId: String
        var title: String
        var url: String?
    }

    private var current: Sample?
    private var since = Date.now
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Screen locked: nothing is activity until it unlocks.
    private var locked = false
    /// Called with each finished stretch; the controller classifies and stores it.
    var onStretch: (Sample, Date, Date) -> Void = { _, _, _ in }

    static let idleCutoff: TimeInterval = 120

    func start(interval: TimeInterval = 5) {
        let nc = NSWorkspace.shared.notificationCenter
        observers = [
            nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.sample() }
            },
            // Asleep or locked: close the stretch and log nothing until the next sample.
            nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause() }
            },
            nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause() }
            },
        ]
        let dnc = DistributedNotificationCenter.default()
        observers += [
            dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.pause(); self?.locked = true }
            },
            dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.locked = false; self?.sample() }
            },
        ]
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        sample()
    }

    func sample() {
        let now = Date.now
        if let current { onStretch(current, since, now) }
        since = now
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        // Watching a video means no input for minutes; that's still time on whatever is in front, not idle.
        guard idle <= Self.idleCutoff || Self.videoPlaying, !locked else { current = nil; return }
        // Cosmo's own panel or drift card isn't activity: the stretch before it keeps running (else the card
        // that just came up would read as "back on task" and close itself).
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { return }
        guard var next = Self.read(), next.bundleId != "com.apple.loginwindow" else { current = nil; return }
        if let current, current.bundleId == next.bundleId, current.title == next.title { next.url = current.url }
        current = next
        fetchURL(for: next)
    }

    private let scriptQueue = DispatchQueue(label: "cosmo.activity.applescript")
    private var fetching = false

    /// The address comes from AppleScript, which blocks until the browser answers (or its consent prompt is dealt
    /// with), so it runs off the main thread and lands in the current sample when it arrives. One read at a time.
    private func fetchURL(for s: Sample) {
        guard Self.browsers.contains(s.bundleId), !fetching else { return }
        fetching = true
        let bid = s.bundleId
        scriptQueue.async {
            let url = Self.browserURL(bundleId: bid)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.fetching = false
                if self.current?.bundleId == bid { self.current?.url = url }
            }
        }
    }

    private func pause() {
        if let current { onStretch(current, since, .now) }
        current = nil
        since = .now
    }

    // MARK: reading

    /// Something is holding the display awake, which browsers and players do while a video plays.
    /// ponytail: system-wide (caffeinate/Amphetamine count too); per-pid via IOPMCopyAssertionsByProcess if that misleads.
    static var videoPlaying: Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
              let d = status?.takeRetainedValue() as? [String: Int] else { return false }
        return (d["PreventUserIdleDisplaySleep"] ?? 0) > 0
    }

    static func read() -> Sample? {
        guard let app = NSWorkspace.shared.frontmostApplication, let bid = app.bundleIdentifier else { return nil }
        return Sample(app: app.localizedName ?? bid, bundleId: bid, title: windowTitle(pid: app.processIdentifier), url: nil)
    }

    /// Needs Accessibility permission; empty without it.
    static func windowTitle(pid: pid_t) -> String {
        guard AXIsProcessTrusted() else { return "" }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1)    // a hung app costs at most a second, not the 6s default
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success, let window else { return "" }
        var title: CFTypeRef?
        AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title)
        return (title as? String) ?? ""
    }

    nonisolated static let chromium = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser",
                           "company.thebrowser.dia", "com.vivaldi.Vivaldi", "com.operasoftware.Opera"]
    nonisolated static let browsers = Set(chromium + ["com.apple.Safari", "org.mozilla.firefox"])

    /// Safari and Chromium browsers via AppleScript (Automation permission, asked per browser). Firefox, and any browser
    /// that doesn't answer: the window title names the site (Classifier.titleSites).
    nonisolated static func browserURL(bundleId: String) -> String? {
        let source: String
        if bundleId == "com.apple.Safari" {
            source = "with timeout of 2 seconds\n" + #"tell application id "com.apple.Safari" to get URL of front document"# + "\nend timeout"
        } else if chromium.contains(bundleId) {
            source = "with timeout of 2 seconds\n" + #"tell application id "\#(bundleId)" to get URL of active tab of front window"# + "\nend timeout"
        } else {
            return nil
        }
        var error: NSDictionary?
        let url = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue
        return url?.isEmpty == false ? url : nil
    }

    // MARK: permission

    /// One-time explainer, then the system Accessibility prompt. Automation prompts come per browser on first read.
    static func explainOnce() {
        guard !UserDefaults.standard.bool(forKey: "activityExplained"), !AXIsProcessTrusted() else { return }
        UserDefaults.standard.set(true, forKey: "activityExplained")
        let alert = NSAlert()
        alert.messageText = "Let Cosmo see what you're working on"
        alert.informativeText = """
            Lock in and Stats use the front app, its window title and your browser's address. \
            Cosmo checks every few seconds and keeps everything on this Mac.

            Next, macOS asks for Accessibility (window titles). Each browser asks once for Automation (addresses).
            """
        alert.addButton(withTitle: "Continue")
        alert.addButton(withTitle: "Not now")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }
}
