import AppKit
import CosmoCore
import Observation

/// Schedules the background agent jobs: classifier batch every 5 min (only when something is queued), calendar sorter
/// when the app asks, nightly at the first launch/wake/unlock after 3am, then the daily check-in.
/// Settings reads its state and calls "Run now".
@Observable
final class AgentRunner {
    private let store: Store
    private let classifier: Classifier
    let triage = CalendarTriage()
    /// The sorter (or nightly) answered something: re-read the calendar so imports land.
    @ObservationIgnored var onTriaged: () -> Void = {}
    /// First launch/wake/unlock after 3am without a check-in today (after the nightly, so it can mention new prep).
    @ObservationIgnored var onCheckInDue: () -> Void = {}
    /// Today's calendar context, so the planner fits prep into free time.
    @ObservationIgnored var events: () -> [CalendarEvent] = { [] }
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
            MainActor.assumeIsolated { self?.morning() }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.morning() }
        }
        morning()
    }

    /// Nightly (if due) → its sorter batch → check-in. Without a nightly to wait on, the check-in comes now.
    private func morning() {
        nightlyIfDue()
        if !running.contains(.nightly) { checkInIfDue() }
    }

    private func checkInIfDue() {
        let d = UserDefaults.standard
        guard Calendar.current.component(.hour, from: .now) >= 3, d.string(forKey: "lastCheckIn") != Store.dayKey(.now) else { return }
        onCheckInDue()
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
        if job == .calendar, triage.pending.isEmpty { return }
        running.insert(job)
        let store = store, classifier = classifier, triage = triage
        let free = Planner.freeMin(items: (try? store.activeItems()) ?? [], events: events(), now: .now)
        let generate: @Sendable (String, String) async throws -> String = { system, prompt in
            try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: false, maxTokens: 1000)   // ≤ maxBatch results
        }
        Task {
            let t0 = ContinuousClock.now
            var error: String?
            switch job {
            case .classifier:
                let focus = ((try? store.activeItems()) ?? []).filter { $0.isFocus && $0.completedAt == nil }.map(\.title)
                do {
                    try await classifier.runBatch(store: store, focus: focus, generate: generate)
                } catch let e { error = String(describing: e) }
            case .calendar:
                do {
                    if try await triage.runBatch(store: store, generate: generate) > 0 { onTriaged() }
                } catch let e { error = String(describing: e) }
            case .nightly:
                try? store.setSetting("lastNightly", Store.dayKey(.now))
                try? store.pruneActivity(before: .now.addingTimeInterval(-90 * 86_400))
                let report = await Nightly.run(store: store, freeMin: free) { system, prompt, thinking, maxTokens in
                    try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: thinking, maxTokens: maxTokens)
                }
                error = report.errors.first
                if (try? await triage.runBatch(store: store, generate: generate)) ?? 0 > 0 { onTriaged() }
            case .capture: break
            }
            store.recordLLMCall(job, latencyMs: Int((ContinuousClock.now - t0) / .milliseconds(1)), error: error)
            running.remove(job)
            revision += 1
            if job == .nightly { checkInIfDue() }
        }
    }
}
