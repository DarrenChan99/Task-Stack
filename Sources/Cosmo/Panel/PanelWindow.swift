import AppKit
import SwiftUI

/// Borderless, transparent panel used for the main panel, the capture pill, the takeover and the decision card.
final class FloatingPanel: NSPanel {
    var allowsKey = true

    init(size: NSSize, level: NSWindow.Level = .popUpMenu) {
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        self.level = level
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }

    func host(_ view: some View) {
        let hosting = FirstMouseHostingView(rootView: view)
        hosting.sizingOptions = []
        contentView = hosting
    }

    /// User-initiated → key (takes typing); Cosmo-initiated → front only, so it never steals the keyboard.
    func present(key: Bool) {
        key ? makeKeyAndOrderFront(nil) : orderFrontRegardless()
    }

    /// Screen with the mouse, the closest proxy for "active screen" without Accessibility access.
    static var activeScreen: NSScreen {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens[0]
    }
}

/// A card shown without key still answers the first click (no "click to focus, click again").
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The panel under the menu bar icon: 440 wide, as tall as its content up to 880. Closes on outside click unless pinned (nag level 3).
@Observable
final class PanelController {
    static let size = NSSize(width: 440, height: 880)
    let panel = FloatingPanel(size: PanelController.size)
    private(set) var pinned = false
    private(set) var isOpen = false
    @ObservationIgnored private var contentHeight = PanelController.size.height
    @ObservationIgnored var anchor: () -> NSRect? = { nil }
    @ObservationIgnored private var outsideClick: Any?

    init(content: some View) {
        panel.host(content)
    }

    /// Tallest the panel may be on the active screen.
    static var maxHeight: CGFloat { min(size.height, FloatingPanel.activeScreen.visibleFrame.height - 12) }

    func toggle() { isOpen && !pinned ? close() : show() }

    func show(pin: Bool = false, key: Bool = true) {
        pinned = pinned || pin
        position()
        panel.present(key: key)
        isOpen = true
        if outsideClick == nil {
            outsideClick = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.pinned else { return }
                    // A click on the menu bar icon is the toggle's job; closing here would let toggle() reopen it.
                    if let a = self.anchor(), NSMouseInRect(NSEvent.mouseLocation, a, false) { return }
                    self.close()
                }
            }
        }
    }

    func unpin() { pinned = false }

    /// Called by the root view with the height its content wants; keeps the top edge pinned under the menu bar.
    func fit(height: CGFloat) {
        guard height > 0, abs(height - contentHeight) >= 1 else { return }
        contentHeight = height
        if isOpen { position() }
    }

    func close() {
        pinned = false
        isOpen = false
        panel.orderOut(nil)
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
    }

    private func position() {
        let screen = FloatingPanel.activeScreen
        let visible = screen.visibleFrame
        let h = min(contentHeight, Self.maxHeight)
        let a = anchor() ?? NSRect(x: visible.maxX - 40, y: visible.maxY, width: 0, height: 0)
        var x = a.midX - Self.size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - Self.size.width - 8)
        panel.setFrame(NSRect(x: x, y: visible.maxY - h - 6, width: Self.size.width, height: h), display: true)
    }
}
