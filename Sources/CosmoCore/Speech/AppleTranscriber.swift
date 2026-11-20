@preconcurrency import AVFoundation
import Foundation
import Speech

/// On-device transcription with SpeechAnalyzer + SpeechTranscriber (macOS 26).
@MainActor
public final class AppleTranscriber: Transcriber {
    private var engine: AVAudioEngine?
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?
    /// Bumped by every start/stop so a start still awaiting permission or assets gives up if stopped meanwhile.
    private var session = 0

    public init() {}

    public func start(onText: @escaping @MainActor (String) -> Void, onLevel: @escaping @Sendable @MainActor (Float) -> Void) async throws {
        session += 1
        let mine = session
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw TranscriberError.micDenied }
        guard session == mine else { return }
        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: .current) ?? Locale(identifier: "en-US")
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw TranscriberError.noAudioFormat
        }
        guard session == mine else { return }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.analyzer = analyzer
        input = continuation

        results = Task {
            var finalized = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal { finalized += text }
                    onText((result.isFinal ? finalized : finalized + text).trimmingCharacters(in: .whitespaces))
                }
            } catch {}
        }
        try await analyzer.start(inputSequence: stream)
        guard session == mine else {
            continuation.finish()
            await analyzer.cancelAndFinishNow()
            return
        }

        let engine = AVAudioEngine()
        let node = engine.inputNode
        let micFormat = node.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: format) else { throw TranscriberError.noAudioFormat }
        node.installTap(onBus: 0, bufferSize: 2048, format: micFormat,
                        block: Self.tap(converter: converter, format: format, input: continuation, onLevel: onLevel))
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    public func stop() async {
        session += 1
        // Detach this session's objects before awaiting, so a new start() isn't torn down by this stop.
        let (engine, analyzer, input, results) = (self.engine, self.analyzer, self.input, self.results)
        (self.engine, self.analyzer, self.input, self.results) = (nil, nil, nil, nil)
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        input?.finish()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        results?.cancel()
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    private nonisolated static func tap(converter: AVAudioConverter, format: AVAudioFormat,
                                        input: AsyncStream<AnalyzerInput>.Continuation,
                                        onLevel: @escaping @Sendable @MainActor (Float) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            if let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 {
                var sum: Float = 0
                for i in 0..<Int(buffer.frameLength) { sum += samples[i] * samples[i] }
                let level = min(1, sqrt(sum / Float(buffer.frameLength)) * 8)
                Task { @MainActor in onLevel(level) }
            }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 1
            guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var fed = false  // convert() calls the block synchronously
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if fed { status.pointee = .noDataNow; return nil }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
        }
    }
}
