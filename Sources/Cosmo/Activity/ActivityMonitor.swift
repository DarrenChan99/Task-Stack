import AppKit
import ApplicationServices
import CosmoCore

/// Front app + window title (Accessibility) + browser address (AppleScript) on every app switch and every 15s.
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
    /// Called with each finished stretch; the controller classifies and stores it.
    var onStretch: (Sample, Date, Date) -> Void = { _, _, _ in }

    static let idleCutoff: TimeInterval = 120

    func start(interval: TimeInterval = 15) {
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
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        sample()
    }

    func sample() {
        let now = Date.now
        if let current { onStretch(current, since, now) }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        current = idle > Self.idleCutoff ? nil : Self.read()
        since = now
    }

    private func pause() {
        if let current { onStretch(current, since, .now) }
        current = nil
        since = .now
    }

    // MARK: reading

    static func read() -> Sample? {
        guard let app = NSWorkspace.shared.frontmostApplication, let bid = app.bundleIdentifier else { return nil }
        return Sample(app: app.localizedName ?? bid, bundleId: bid, title: windowTitle(pid: app.processIdentifier),
                      url: browserURL(bundleId: bid))
    }

    /// Needs Accessibility permission; empty without it.
    static func windowTitle(pid: pid_t) -> String {
        guard AXIsProcessTrusted() else { return "" }
        let app = AXUIElementCreateApplication(pid)
        var window: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &window) == .success, let window else { return "" }
        var title: CFTypeRef?
        AXUIElementCopyAttributeValue(window as! AXUIElement, kAXTitleAttribute as CFString, &title)
        return (title as? String) ?? ""
    }

    static let chromium = ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser",
                           "com.vivaldi.Vivaldi", "com.operasoftware.Opera"]
    static let browsers = Set(chromium + ["com.apple.Safari", "org.mozilla.firefox"])

    /// Safari and Chromium browsers via AppleScript (Automation permission, asked per browser). Firefox: title only.
    static func browserURL(bundleId: String) -> String? {
        let source: String
        if bundleId == "com.apple.Safari" {
            source = #"tell application id "com.apple.Safari" to get URL of front document"#
        } else if chromium.contains(bundleId) {
            source = #"tell application id "\#(bundleId)" to get URL of active tab of front window"#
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
            Cosmo checks every 15 seconds and keeps everything on this Mac.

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
