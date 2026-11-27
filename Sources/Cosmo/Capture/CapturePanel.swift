import Synchronization
import AppKit
import CosmoCore
import KeyboardShortcuts
import SwiftUI

extension KeyboardShortcuts.Name {
    static let capture = Self("capture", default: .init(.space, modifiers: .option))
}

@Observable
final class CaptureModel {
    enum Phase { case listening, typing, saved, shrinking, chip }

    var phase = Phase.listening
    var text = ""
    var levels = [Float](repeating: 0, count: 9)
    var saved: [ParsedCapture] = []
    /// Last text the transcriber wrote; any other edit means the user typed.
    @ObservationIgnored var transcript = ""

    /// One row per parsed item (at most `maxRows`). A lone item needs no title (the text is right there) and keeps its estimate.
    var tagRows: [(title: String?, tags: [String])] {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        let parsed = RuleParser.parseMany(text).prefix(CaptureController.maxRows)
        return parsed.map { p in parsed.count == 1 ? (nil, p.tags(now: .now)) : (p.title, Array(p.tags(now: .now).prefix(2))) }
    }

    func push(level: Float) {
        levels.removeFirst()
        levels.append(level)
    }
}

/// Bottom-center pill: listens on open, any keystroke or click switches to typing, Enter saves, Esc closes,
/// ⌘Z or Undo reverses the capture while the chip is up.
final class CaptureController {
    static let maxRows = 4
    static let size = NSSize(width: 260, height: 56 + CGFloat(maxRows) * 22)
    let model = CaptureModel()
    private let panel = FloatingPanel(size: CaptureController.size, level: .floating)
    private let service: CaptureService
    private let calendar: CalendarService
    private let store: Store
    /// Apple model generator warmed when the pill opens; nil when Apple Intelligence isn't available.
    private var generate: CaptureLLM.Generator?
    /// Save waiting on the model; ⌘Z before it lands cancels it.
    private var pending: Task<Void, Never>?
    /// Bumped on every open/submit so a late save from an earlier pill can't touch this pill's undo state.
    private var seq = 0
    private let transcriber: Transcriber = AppleTranscriber()
    private var keyMonitor: Any?
    private var logId: Int64?
    private var timers: [DispatchWorkItem] = []
    /// Debug override; the Settings switch is UserDefaults "listenOnOpen".
    var listenOnOpen = true
    /// Returns true when a takeover card was showing and is now key.
    var focusCard: () -> Bool = { false }
    private var listens: Bool { listenOnOpen && (UserDefaults.standard.object(forKey: "listenOnOpen") as? Bool ?? true) }

    init(store: Store, calendar: CalendarService) {
        service = CaptureService(store: store)
        self.calendar = calendar
        self.store = store
        panel.hasShadow = false
        panel.host(CaptureView(model: model, onSubmit: { [weak self] in self?.submit() },
                               onUndo: { [weak self] in self?.undo() },
                               onType: { [weak self] in self?.switchToTyping() }))
        KeyboardShortcuts.onKeyUp(for: .capture) { [weak self] in
            guard let self else { return }
            if self.focusCard() { return }   // a card Cosmo put up (click-only) takes the keyboard instead
            self.toggle()
        }
    }

    var isOpen: Bool { panel.isVisible }
    var window: NSWindow { panel }

    func toggle() { isOpen ? close() : open() }

    func open() {
        cancelTimers()
        logId = nil
        pending = nil
        seq += 1
        generate = CaptureLLM.warmed()
        if store.agentEnabled(.capture) { Task { await LocalModel.shared.prewarm() } }
        model.text = ""
        model.transcript = ""
        model.saved = []
        model.levels = .init(repeating: 0, count: 9)
        model.phase = listens ? .listening : .typing
        let visible = FloatingPanel.activeScreen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: visible.midX - Self.size.width / 2, y: visible.minY + 12))
        panel.makeKeyAndOrderFront(nil)
        installKeys()
        if listens { startListening() }
    }

    func close() {
        cancelTimers()
        removeKeys()
        panel.orderOut(nil)
        Task { await transcriber.stop() }
    }

    private func startListening() {
        Task {
            do {
                try await transcriber.start(onText: { [weak self] text in
                    guard let self, self.model.phase == .listening else { return }
                    self.model.transcript = text
                    self.model.text = text
                }, onLevel: { [weak self] level in
                    self?.model.push(level: level)
                })
            } catch {
                NSLog("Cosmo transcriber unavailable: \(error)")
                switchToTyping()
            }
        }
    }

    func switchToTyping() {
        guard model.phase == .listening else { return }
        model.phase = .typing
        Task { await transcriber.stop() }
    }

    func submit() {
        let text = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard model.phase == .listening || model.phase == .typing else { return }
        guard !text.isEmpty else { return close() }
        Task { await transcriber.stop() }
        // Rule result shows at once; the save waits for the model (≤ CaptureLLM.timeout) and the pill swaps in its result.
        model.saved = RuleParser.parseMany(text)
        seq += 1
        let mine = seq
        let task = Task {
            let parsed = await parse(text, generate: generate)
            guard !Task.isCancelled else { return }
            do {
                let id = try service.capture(parsed, raw: text, addEvent: calendar.add).logId
                guard seq == mine else { return }     // pill reopened meanwhile: saved, but not this pill's to undo
                logId = id
                model.saved = parsed
            } catch {
                NSLog("Cosmo capture failed: \(error)")
            }
            if seq == mine { pending = nil }
        }
        pending = task
        // glow 300ms → shrink 400ms → Undo chip alone → gone at 4s (the save finishes even if the pill has closed)
        model.phase = .saved
        after(0.3) { self.model.phase = .shrinking }
        after(1.4) { self.model.phase = .chip }
        after(4.0) { self.close() }
    }

    /// Typed into the panel's add field: same parse and save as the pill, no pill.
    func save(_ text: String) {
        Task {
            let parsed = await parse(text, generate: CaptureLLM.warmed())
            do { _ = try service.capture(parsed, raw: text, addEvent: calendar.add) } catch { NSLog("Cosmo capture failed: \(error)") }
        }
    }

    /// Qwen (if enabled and downloaded) → Apple model → rules. One counted call per capture, with its latency.
    private func parse(_ text: String, generate: CaptureLLM.Generator?) async -> [ParsedCapture] {
        var chain: [(CaptureLLM.Generator, Double)] = []
        let qwen = store.agentEnabled(.capture) && LocalModel.isDownloaded
        if qwen { chain.append(({ try await CaptureLLM.qwenGenerate($0) }, CaptureLLM.qwenTimeout)) }
        if let generate { chain.append((generate, CaptureLLM.timeout)) }
        guard !chain.isEmpty else { return RuleParser.parseMany(text) }
        let t0 = ContinuousClock.now
        let used = Mutex<Int?>(nil)
        let parsed = await CaptureLLM.parse(text, chain: chain, onUse: { i in used.withLock { $0 = i } })
        let ms = Int((ContinuousClock.now - t0) / .milliseconds(1))
        let which = used.withLock { $0 }
        store.recordLLMCall(.capture, latencyMs: ms,
                            error: qwen && which != 0 ? (which == nil ? "Fell back to rules" : "Fell back to Apple model") : nil)
        return parsed
    }

    func undo() {
        if let pending {
            pending.cancel()
            self.pending = nil
        } else if let logId {
            _ = try? service.undo(logId: logId, removeEvent: calendar.remove)
        }
        close()
    }

    private func after(_ seconds: Double, _ work: @escaping () -> Void) {
        let item = DispatchWorkItem(block: work)
        timers.append(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func cancelTimers() {
        timers.forEach { $0.cancel() }
        timers = []
    }

    /// Esc anywhere; ⌘Z while saved. Other keys reach the text field, which flips listening → typing.
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            if event.keyCode == 53 { self.close(); return nil }   // Esc
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z", self.logId != nil || self.pending != nil {
                self.undo()
                return nil
            }
            return event
        }
    }

    private func removeKeys() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}
