import CosmoCore
import Foundation
import Observation

/// Lock in state (manual toggle + schedules), activity logging, and drift checks after every sample.
@Observable
final class LockInController {
    private let store: Store
    @ObservationIgnored let classifier = Classifier()
    @ObservationIgnored private let monitor = ActivityMonitor()
    private(set) var isOn = false
    /// Every drift evaluation (nil = not drifting); NagScheduler turns it into the takeover.
    @ObservationIgnored var onDrift: (DriftDetector.Drift?) -> Void = { _ in }
    @ObservationIgnored var onChange: () -> Void = {}
    /// Current unbroken on-task run while locked in (nil when off), after every sample. Drives the icon meter.
    private(set) var run: TimeInterval?
    @ObservationIgnored var onRun: (TimeInterval?) -> Void = { _ in }
    /// Minutes for a full meter; 1 under -fast so it can be watched.
    var meterFullMin: Double { Debug.fast ? 1 : 50 }

    /// Debug: 10 min → 30 s, 20 of 30 → 60 of 90 s.
    var rules: DriftDetector.Rules { .init(scale: Debug.fast ? 30.0 / 600 : 1) }

    init(store: Store) {
        self.store = store
        refresh()
        monitor.onStretch = { [weak self] s, from, to in self?.log(s, from: from, to: to) }
    }

    func start() { monitor.start(interval: Debug.fast ? 5 : 15) }

    func refresh(now: Date = .now) {
        let was = isOn
        isOn = LockIn.isOn(manual: setting("lockInManual") == "1",
                           offUntil: setting("lockInOffUntil").flatMap(Double.init).map(Date.init(timeIntervalSince1970:)),
                           schedules: (try? store.lockInSchedules()) ?? [], now: now)
        if was != isOn {
            if !isOn { run = nil; onRun(nil) }
            onChange()
        }
    }

    /// Off mid-schedule stays off until that window ends; on is manual until switched off.
    func toggle() {
        let now = Date.now
        if isOn {
            try? store.setSetting("lockInManual", "0")
            let end = LockIn.windowEnd(schedules: (try? store.lockInSchedules()) ?? [], now: now)
            try? store.setSetting("lockInOffUntil", end.map { String($0.timeIntervalSince1970) } ?? "")
        } else {
            try? store.setSetting("lockInManual", "1")
            try? store.setSetting("lockInOffUntil", "")
        }
        refresh(now: now)
        if !isOn { onDrift(nil) }
    }

    /// "This is work": user verdict, wins over everything, relabels the last hour. On a distracting site only that
    /// title (one lecture on YouTube) becomes work, not the whole site.
    func markAsWork(_ drift: DriftDetector.Drift) {
        let key = Classifier.workKey(drift.key, title: drift.title)
        let scoped = key != drift.key
        let category = scoped ? "Other" : (Classifier.rule(drift.key)?.category ?? ((try? store.classifications())?[drift.key]?.category ?? "Other"))
        try? store.setClassification(Classification(key: key, verdict: .on, category: category, source: .user))
        try? store.relabelSegments(key: drift.key, title: scoped ? drift.title : nil, verdict: .on, category: category,
                                   since: .now.addingTimeInterval(-3600))
        onDrift(nil)
    }

    private func setting(_ key: String) -> String? { ((try? store.setting(key)) ?? nil).flatMap { $0.isEmpty ? nil : $0 } }

    private func log(_ s: ActivityMonitor.Sample, from: Date, to: Date) {
        refresh(now: to)
        guard to.timeIntervalSince(from) >= 1 else { return }
        let key = Classifier.key(bundleId: s.bundleId, url: s.url, title: ActivityMonitor.browsers.contains(s.bundleId) ? s.title : nil)
        // Unknowns queue always (not just in Lock in) so Stats sees them; the batch runs behind capture every 5 min.
        let label = classifier.classify(key: key, title: s.title, cache: (try? store.classifications()) ?? [:])
        let seg = ActivitySegment(start: from, end: to, app: s.app, bundleId: s.bundleId, title: s.title, url: s.url,
                                  category: label?.category ?? "Other", verdict: label?.verdict ?? .neutral, lockIn: isOn)
        try? store.logActivity(seg)
        checkDrift(now: to)
        updateRun(now: to)
    }

    private func updateRun(now: Date) {
        let segs = isOn ? ((try? store.segments(from: now.addingTimeInterval(-4 * 3600), to: now)) ?? []).filter(\.lockIn) : nil
        run = segs.map { StatsQueries.currentRun($0, now: now) }
        onRun(run)
    }

    func checkDrift(now: Date = .now) {
        let segs = (try? store.segments(from: now.addingTimeInterval(-rules.window - 60), to: now)) ?? []
        onDrift(DriftDetector.evaluate(segs, now: now, lockedIn: isOn, rules: rules))
    }
}
