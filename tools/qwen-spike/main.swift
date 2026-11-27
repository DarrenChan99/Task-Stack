import CosmoCore
import Foundation

// Phase 0 spike: load the local model, time a cold then two warm capture parses.
// Usage: scripts/build-metallib.sh && swift build --product qwen-spike && cp build/mlx.metallib .build/debug/ && .build/debug/qwen-spike ["text"]
let text = CommandLine.arguments.dropFirst().first ?? "dentist friday 3pm and finish essay by thursday, also gym every day at 7"
func secs(_ d: Duration) -> String { String(format: "%.2fs", Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18) }
let clock = ContinuousClock()
print("model \(LocalModel.modelID) downloaded=\(LocalModel.isDownloaded)")
var t = clock.now
try await LocalModel.shared.download()
print("load \(secs(clock.now - t))")
for run in ["cold-first-call", "warm", "warm"] {
    t = clock.now
    let items = try await CaptureLLM.qwenGenerate(text)
    print("\(run) \(secs(clock.now - t)) → \(items.map { "\($0.kind.rawValue):\($0.title)@\($0.whenPhrase)" })")
}
let prepSys = """
    You plan prep sessions for one upcoming deadline. Return 2 to 4 small steps that get it done before it is due, \
    spread over the days before. Reply with JSON only:
    {"items":[{"title":"1-6 words","whenPhrase":"a day word like 'tomorrow', 'monday', 'in 3 days'","estimateMin":30}]}
    Never put a step on or after the due day. Never compute dates; use day words only.
    """
t = clock.now
let off = try await LocalModel.shared.generate(system: prepSys, prompt: "Deadline: History essay (120 min of work). Today is Thursday, November 26. Due Monday, November 30, 4 days from now. Pick days only from: tomorrow, saturday, sunday.", thinking: false, maxTokens: 600)
print("thinking-off prep \(secs(clock.now - t)): \(off)")
