import Foundation

/// Speech-to-text engine. Apple's SpeechAnalyzer in the MVP; Qwen3-ASR plugs in here later.
@MainActor
public protocol Transcriber: AnyObject {
    /// Starts listening. `onText` gets the running transcript, `onLevel` a 0…1 mic level for the waveform.
    func start(onText: @escaping @MainActor (String) -> Void, onLevel: @escaping @Sendable @MainActor (Float) -> Void) async throws
    func stop() async
}

public enum TranscriberError: Error {
    case micDenied, noAudioFormat
}
