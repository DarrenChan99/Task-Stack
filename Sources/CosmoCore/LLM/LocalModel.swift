import Foundation
import HuggingFace
import MLX
import MLXHuggingFace
import MLXLLM
import MLXLMCommon
import Tokenizers

/// The one local Qwen model every agent job shares. Loads on first use (downloading ~3GB into Application Support the
/// first time), unloads after `idleSeconds` so an idle Cosmo holds no weights. One model, one call at a time.
public actor LocalModel {
    public static let shared = LocalModel()

    /// Fallback if mlx-swift-lm ever drops qwen3_5: "mlx-community/Qwen3-4B-Instruct-2507-4bit" (only this id changes).
    public static let modelID = "mlx-community/Qwen3.5-4B-MLX-4bit"
    public static var displayName: String { "Qwen3.5 4B (4-bit)" }

    public enum State: Sendable, Equatable {
        case notDownloaded, downloading(Double), loading, loaded, idle, failed(String)

        public var label: String {
            switch self {
            case .notDownloaded: "Not downloaded"
            case .downloading(let f): "Downloading \(Int(f * 100))%"
            case .loading: "Loading"
            case .loaded: "Loaded"
            case .idle: "Idle"
            case .failed(let e): "Failed: \(e)"
            }
        }
    }

    public private(set) var state: State = LocalModel.isDownloaded ? .idle : .notDownloaded
    public var idleSeconds: Double = 60
    private var container: ModelContainer?
    /// The last call's thinking text (delivered apart from the answer).
    public private(set) var lastReasoning = ""
    private var loading: Task<ModelContainer, Error>?
    private var unloadTask: Task<Void, Never>?
    /// One generation at a time (the actor alone is reentrant at every await); capture jumps the line.
    private let gate = AsyncGate()
    private var inFlight = 0

    public static var cacheDir: URL { URL.applicationSupportDirectory.appending(path: "Cosmo/models") }

    /// True once the weights are on disk (HubCache layout: models--org--name/snapshots/<rev>/model.safetensors).
    public nonisolated static var isDownloaded: Bool {
        let snaps = cacheDir.appending(path: "models--" + modelID.replacingOccurrences(of: "/", with: "--") + "/snapshots")
        let revs = (try? FileManager.default.contentsOfDirectory(atPath: snaps.path)) ?? []
        return revs.contains { FileManager.default.fileExists(atPath: snaps.appending(path: "\($0)/model.safetensors").path) }
    }

    /// Hotkey / pill open: start loading so the capture call doesn't pay the cold start. Never downloads on its own.
    public func prewarm() {
        guard Self.isDownloaded || loading != nil else { return }
        _ = Task { try? await self.loaded() }
    }

    /// Explicit "Download" in Settings.
    public func download() async throws { _ = try await loaded() }

    public func unload() {
        loading?.cancel()
        loading = nil
        container = nil
        MLX.Memory.clearCache()
        if case .failed = state {} else { state = Self.isDownloaded ? .idle : .notDownloaded }
    }

    private func loaded() async throws -> ModelContainer {
        if let container { return container }
        if let loading { return try await loading.value }
        state = Self.isDownloaded ? .loading : .downloading(0)
        let task = Task { () throws -> ModelContainer in
            try FileManager.default.createDirectory(at: Self.cacheDir, withIntermediateDirectories: true)
            // Anonymous: the weights are public, and a stale HF token on this Mac would 401.
            let hub = HubClient(host: HubClient.defaultHost, tokenProvider: .none, cache: HubCache(cacheDirectory: Self.cacheDir))
            return try await LLMModelFactory.shared.loadContainer(
                from: #hubDownloader(hub), using: #huggingFaceTokenizerLoader(),
                configuration: ModelConfiguration(id: Self.modelID)
            ) { p in Task { await self.progress(p.fractionCompleted) } }
        }
        loading = task
        do {
            let c = try await task.value
            container = c
            loading = nil
            state = .loaded
            if inFlight == 0 { scheduleUnload() }
            return c
        } catch {
            loading = nil
            state = .failed(String(describing: error).prefix(80).description)
            throw error
        }
    }

    private func progress(_ f: Double) {
        if f < 1, !Self.isDownloaded { state = .downloading(f) } else if loading != nil { state = .loading }
    }

    private func scheduleUnload() {
        unloadTask?.cancel()
        let secs = idleSeconds
        unloadTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(secs))
            guard !Task.isCancelled else { return }
            await self?.unload()
        }
    }

    /// One greedy completion. `thinking` toggles Qwen's reasoning block (off for latency-bound jobs).
    public func generate(system: String, prompt: String, thinking: Bool = false, maxTokens: Int = 512,
                         priority: Bool = false) async throws -> String {
        inFlight += 1
        unloadTask?.cancel()
        defer {
            inFlight -= 1
            if inFlight == 0 { scheduleUnload() }    // never unload under a running call
        }
        return try await gate.run(priority: priority) {
            try Task.checkCancellation()           // a capture that already timed out doesn't take its turn
            return try await self.oneCall(system: system, prompt: prompt, thinking: thinking, maxTokens: maxTokens)
        }
    }

    private func oneCall(system: String, prompt: String, thinking: Bool, maxTokens: Int) async throws -> String {
        let c = try await loaded()
        let input = UserInput(chat: [.system(system), .user(prompt)], additionalContext: ["enable_thinking": thinking])
        let lm = try await c.prepare(input: input)
        var out = "", thought = ""
        for await g in try await c.generate(input: lm, parameters: GenerateParameters(maxTokens: maxTokens, temperature: 0)) {
            switch g {
            case .chunk(let s): out += s
            case .reasoning(let s): thought += s
            default: break
            }
            try Task.checkCancellation()
        }
        lastReasoning = thought
        return out
    }
}

/// Model output → typed value: strip any think block / code fence, take the outermost JSON, decode. One retry, then throw.
public enum ModelJSON {
    public struct BadOutput: Error, CustomStringConvertible {
        public let text: String
        public var description: String { "Model returned no usable JSON" }
    }

    public static func extract(_ text: String) -> String? {
        var t = text
        if let end = t.range(of: "</think>") { t = String(t[end.upperBound...]) }
        guard let start = t.firstIndex(where: { $0 == "{" || $0 == "[" }) else { return nil }
        let close: Character = t[start] == "{" ? "}" : "]"
        guard let end = t.lastIndex(of: close), end > start else { return nil }
        return String(t[start...end])
    }

    public static func decode<T: Decodable>(_ type: T.Type, attempts: Int = 2,
                                            _ generate: () async throws -> String) async throws -> T {
        var last = ""
        for _ in 0..<attempts {
            last = try await generate()
            if let json = extract(last), let v = try? JSONDecoder().decode(T.self, from: Data(json.utf8)) { return v }
        }
        throw BadOutput(text: last)
    }
}
