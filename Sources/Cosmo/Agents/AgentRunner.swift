import AppKit
import CosmoCore
import Observation

/// Schedules the background agent jobs: classifier batch every 5 min (only when something is queued),
/// nightly at the first launch/wake after 3am. Settings reads its state and calls "Run now".
@Observable
final class AgentRunner {
    private let store: Store
    private let classifier: Classifier
    private(set) var running: Set<AgentJob> = []
    private(set) var model: LocalModel.State = LocalModel.isDownloaded ? .idle : .notDownloaded
    /// Bumped after each run so Settings re-reads last run / calls / errors from the store.
    private(set) var revision = 0
    @ObservationIgnored private var timers: [Timer] = []

    init(store: Store, classifier: Classifier) {
        self.store = store
        self.classifier = classifier
    }

    func start() {
        timers = [
            Timer.scheduledTimer(withTimeInterval: Debug.fast ? 20 : 300, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.run(.classifier, manual: false) }
            },
            // Model status for Settings (download %, loaded → idle after 60s).
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.pollModel() }
            },
        ]
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.nightlyIfDue() }
        }
        nightlyIfDue()
    }

    private func nightlyIfDue() {
        guard Nightly.isDue(lastRunDay: (try? store.setting("lastNightly")) ?? nil, now: .now) else { return }
        run(.nightly, manual: false)
    }

    private func pollModel() {
        Task {
            let s = await LocalModel.shared.state
            if s != model { model = s }
        }
    }

    func download() {
        Task {
            do { try await LocalModel.shared.download() } catch { NSLog("Cosmo model download failed: \(error)") }
            pollModel()
        }
    }

    /// Scheduled runs need the job on and the model on disk (they never start the 3GB download); "Run now" too.
    func run(_ job: AgentJob, manual: Bool) {
        guard job != .capture, !running.contains(job), LocalModel.isDownloaded else { return }
        guard manual || store.agentEnabled(job) else { return }
        if job == .classifier, classifier.pending.isEmpty { return }
        running.insert(job)
        let store = store, classifier = classifier
        Task {
            let t0 = ContinuousClock.now
            var error: String?
            switch job {
            case .classifier:
                let focus = ((try? store.activeItems()) ?? []).filter { $0.isFocus && $0.completedAt == nil }.map(\.title)
                do {
                    try await classifier.runBatch(store: store, focus: focus) { system, prompt in
                        try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: false, maxTokens: 1000)   // ≤ maxBatch results
                    }
                } catch let e { error = String(describing: e) }
            case .nightly:
                try? store.setSetting("lastNightly", Store.dayKey(.now))
                try? store.pruneActivity(before: .now.addingTimeInterval(-90 * 86_400))
                let report = await Nightly.run(store: store) { system, prompt, thinking, maxTokens in
                    try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: thinking, maxTokens: maxTokens)
                }
                error = report.errors.first
            case .capture: break
            }
            store.recordLLMCall(job, latencyMs: Int((ContinuousClock.now - t0) / .milliseconds(1)), error: error)
            running.remove(job)
            revision += 1
        }
    }
}
