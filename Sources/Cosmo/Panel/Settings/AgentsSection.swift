import CosmoCore
import SwiftUI

/// The local model and the jobs that use it: status, per-job switch, last run, calls today, Run now.
struct AgentsSection: View {
    let store: Store
    let agents: AgentRunner

    var body: some View {
        let _ = agents.revision   // re-read store values after each run
        VStack(alignment: .leading, spacing: 6) {
            Text("AGENTS").font(.system(size: 11, weight: .semibold)).kerning(0.9).foregroundStyle(Theme.meta).padding(.leading, 4)
            VStack(spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LocalModel.displayName).font(.system(size: 13))
                        Text(agents.model.label).font(.system(size: 11)).foregroundStyle(Theme.meta).lineLimit(1)
                    }
                    Spacer()
                    if agents.model == .notDownloaded || { if case .failed = agents.model { true } else { false } }() {
                        Button("Download (3 GB)") { agents.download() }.buttonStyle(CosmoButtonStyle(height: 26, fontSize: 12))
                    } else if case .downloading(let f) = agents.model {
                        ProgressView(value: f).frame(width: 90).tint(Theme.accent)
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                HStack {
                    Text("Apple model fallback").font(.system(size: 13))
                    Spacer()
                    Text(CaptureLLM.status).font(.system(size: 12)).foregroundStyle(Theme.meta)
                }
                .padding(.horizontal, 12).padding(.vertical, 9)
                ForEach(AgentJob.allCases, id: \.self) { job in JobRow(store: store, agents: agents, job: job) }
            }
            .card(14)
        }
    }
}

private struct JobRow: View {
    let store: Store
    let agents: AgentRunner
    let job: AgentJob
    @State private var on = true

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(job.title).font(.system(size: 13))
                Text(detail).font(.system(size: 11)).foregroundStyle(store.agentLastError(job) == nil ? Theme.meta : Theme.amber)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer()
            if job != .capture {
                if agents.running.contains(job) {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Run now") { agents.run(job, manual: true) }
                        .buttonStyle(CosmoButtonStyle(kind: .plain, height: 24, fontSize: 11))
                        .disabled(!LocalModel.isDownloaded)
                }
            }
            Toggle("", isOn: $on).toggleStyle(.switch).controlSize(.small).tint(Theme.green).labelsHidden()
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .onAppear { on = store.agentEnabled(job) }
        .onChange(of: on) { _, v in store.setAgentEnabled(job, v) }
    }

    private var detail: String {
        var parts = ["\(store.llmCallsToday(job)) today"]
        if let last = store.agentLastRun(job) { parts.append("last " + last.formatted(.relative(presentation: .named))) }
        if job == .capture, let ms = store.agentLastLatencyMs(job) { parts.append(String(format: "%.1fs", Double(ms) / 1000)) }
        if let e = store.agentLastError(job) { parts.append(e) }
        return parts.joined(separator: " · ")
    }
}

/// Wrapping removable chips.
struct FlowChips: View {
    let chips: [String]
    let remove: (String) -> Void

    var body: some View {
        if chips.isEmpty {
            Text("YouTube, social and games already count. Add anything else that pulls you off task.")
                .font(.system(size: 11)).foregroundStyle(Theme.meta)
        } else {
            FlowLayout(spacing: 6) {
                ForEach(chips, id: \.self) { c in
                    HStack(spacing: 4) {
                        Text(c).font(.system(size: 11))
                        Button { remove(c) } label: { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).frame(width: 16, height: 16).contentShape(Rectangle()) }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(c)")
                    }
                    .padding(.horizontal, 8).frame(height: 22)
                    .background(Theme.red.opacity(0.18), in: Capsule())
                }
            }
        }
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: .init(s))
                x += s.width + spacing
            }
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], y: CGFloat, width: CGFloat, height: CGFloat)] = []
        var cur: [Int] = [], x: CGFloat = 0, h: CGFloat = 0, y: CGFloat = 0
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            if x > 0, x + s.width > width {
                rows.append((cur, y, x - spacing, h)); y += h + spacing; cur = []; x = 0; h = 0
            }
            cur.append(i); x += s.width + spacing; h = max(h, s.height)
        }
        if !cur.isEmpty { rows.append((cur, y, x - spacing, h)) }
        return rows
    }
}
