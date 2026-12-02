import AppKit
import CosmoCore
import SwiftUI

/// Debug launch arguments (`open build/Cosmo.app --args -fast YES`):
/// -fast YES        nag timings in seconds instead of minutes
/// -db PATH         use a scratch database instead of ~/Library/Application Support/Cosmo/cosmo.sqlite (no sync)
/// -syncFolder PATH  sync snapshots there instead of iCloud Drive/Cosmo (also turns sync on with -db)
/// -syncMacId X     pretend to be another Mac (swap tests with two -db paths on one Mac)
/// -settings YES    open the panel on Settings
/// -icon N          force menu bar icon state 0…4 (checks every state renders)
/// -seed YES        insert sample items
/// -openPanel YES   open the panel at launch
/// -tab week|month|stats  start the panel on that tab (-showComing YES expands Coming up)
/// -captureText S  open the capture pill in typing mode with S
/// -captureSubmit YES  …and press Enter on it (end-to-end save, model included)
/// -snapshotTakeover PATH  same, for the first drift card
/// -iconSheet PATH  render every menu bar icon state (×4, dark and light) to a PNG and quit
/// -checkIn YES    with -openPanel, open on the daily check-in
/// -snapshot PATH   render the open panel to a PNG and quit (for checking layout without screen access)
/// -snapshotEditor PATH  render the item editor for the first open item (-editKind deadline|task|habit picks the kind)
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

    static func editorIfRequested(_ model: AppModel) {
        guard UserDefaults.standard.string(forKey: "snapshotEditor") != nil else { return }
        let kind = UserDefaults.standard.string(forKey: "editKind").flatMap(ItemKind.init(rawValue:))
        guard let item = model.items.first(where: { $0.completedAt == nil && (kind == nil || $0.kind == kind) }) else { return }
        let view = ItemEditor(item: item, model: model) {}.background(Color(white: 0.16))
        let size = NSHostingController(rootView: view).sizeThatFits(in: NSSize(width: 300, height: 2000))
        let panel = FloatingPanel(size: size)
        panel.host(view)
        panel.setContentSize(size)
        panel.present(key: false)
        snapshotIfRequested(panel, key: "snapshotEditor")
    }

    static func iconSheetIfRequested() {
        guard let path = UserDefaults.standard.string(forKey: "iconSheet") else { return }
        typealias S = StatusItemController
        // idle · work left · L1 · L2 · L3 overdue · L4 pill · off-task · locked 0/50/90% · laps 2 and 5 · drifting · locked + overdue
        let states: [NSImage] = [S.image(for: .outline, workLeft: false), S.image(for: .outline), S.image(for: .dot), S.image(for: .solid),
                                 S.image(for: .alert), S.image(for: .counter(minutes: 50)), S.image(for: .outline, hint: true)]
            + [(0.0, 0), (0.5, 0), (0.9, 0), (0.3, 2), (0.3, 5)].map { S.image(for: .outline, locked: true, meter: $0) }
            + [S.image(for: .outline, locked: true, meter: (0.4, 1), drifting: true), S.image(for: .alert, locked: true, meter: (0.5, 1))]
        let scale: CGFloat = 4
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(76 * CGFloat(states.count) * scale), pixelsHigh: Int(2 * 26 * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        for (row, appearance) in [NSAppearance.Name.darkAqua, .aqua].enumerated() {
            NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
                (appearance == .darkAqua ? NSColor(white: 0.15, alpha: 1) : NSColor(white: 0.92, alpha: 1)).setFill()
                NSRect(x: 0, y: CGFloat(row) * 26 * scale, width: 76 * CGFloat(states.count) * scale, height: 26 * scale).fill()
                for (i, img) in states.enumerated() {
                    let size = NSSize(width: img.size.width * scale, height: img.size.height * scale)
                    let origin = NSPoint(x: CGFloat(i) * 76 * scale + 8 * scale, y: CGFloat(row) * 26 * scale + 4 * scale)
                    if img.isTemplate {
                        // the menu bar tints template images with the label colour
                        let tinted = NSImage(size: img.size, flipped: false) { r in
                            img.draw(in: r)
                            NSColor.labelColor.set()
                            r.fill(using: .sourceAtop)
                            return true
                        }
                        tinted.draw(in: NSRect(origin: origin, size: size))
                    } else {
                        img.draw(in: NSRect(origin: origin, size: size))
                    }
                }
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        NSApp.terminate(nil)
    }
}
