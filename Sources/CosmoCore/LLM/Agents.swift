import Foundation

/// Cosmo's own on-device model jobs. All share `LocalModel`; per-job state lives in the `setting` table.
public enum AgentJob: String, CaseIterable, Sendable {
    case capture, classifier, calendar, nightly

    public var title: String {
        switch self {
        case .capture: "Capture"
        case .classifier: "Window classifier"
        case .calendar: "Calendar sorter"
        case .nightly: "Nightly planner"
        }
    }

    func key(_ field: String) -> String { "agent.\(rawValue).\(field)" }
}

extension Store {
    private func get(_ key: String) -> String? { (try? setting(key)) ?? nil }

    public func agentEnabled(_ job: AgentJob) -> Bool { get(job.key("enabled")) != "0" }
    public func setAgentEnabled(_ job: AgentJob, _ on: Bool) { try? setSetting(job.key("enabled"), on ? "1" : "0") }

    public func agentLastRun(_ job: AgentJob) -> Date? {
        get(job.key("lastRun")).flatMap(Double.init).map(Date.init(timeIntervalSince1970:))
    }

    public func agentLastError(_ job: AgentJob) -> String? { get(job.key("error")).flatMap { $0.isEmpty ? nil : $0 } }
    public func agentLastLatencyMs(_ job: AgentJob) -> Int? { get(job.key("latencyMs")).flatMap(Int.init) }

    /// Model calls today for one job. Capture keeps the pre-agents key so today's count survives the upgrade.
    public func llmCallsToday(_ job: AgentJob = .capture, now: Date = .now) -> Int {
        let parts = get(job == .capture ? "llmCalls" : job.key("calls"))?.split(separator: "=") ?? []
        return parts.count == 2 && parts[0] == Store.dayKey(now) ? Int(parts[1]) ?? 0 : 0
    }

    /// One model call: bumps today's count, stamps last run, records latency and clears or sets the error.
    public func recordLLMCall(_ job: AgentJob = .capture, now: Date = .now, latencyMs: Int? = nil, error: String? = nil) {
        try? setSetting(job == .capture ? "llmCalls" : job.key("calls"), "\(Store.dayKey(now))=\(llmCallsToday(job, now: now) + 1)")
        try? setSetting(job.key("lastRun"), String(now.timeIntervalSince1970))
        if let latencyMs { try? setSetting(job.key("latencyMs"), String(latencyMs)) }
        try? setSetting(job.key("error"), error ?? "")
    }
}
