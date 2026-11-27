import Foundation
import Testing
@testable import CosmoCore

/// Real captures against the on-device model. Opt in: RUN_MODEL_TESTS=1 scripts/test.sh --filter PromptGolden
/// Target ≥ 18/20 (right kinds, count, and dates). Below that, the upgrade is Qwen3 via Ollama.
@Suite struct PromptGoldenTests {
    struct Case {
        var text: String
        var kinds: [ItemKind]
        var hours: [Int?] = []      // expected hour of dueAt per item (nil = no date); empty = don't check
    }

    static let cases: [Case] = [
        .init(text: "dentist friday 3pm and finish essay by thursday, also gym every day at 7", kinds: [.event, .task, .habit], hours: [15, 9, nil]),
        .init(text: "buy milk", kinds: [.task], hours: [nil]),
        .init(text: "remind me to call mom at 6pm", kinds: [.reminder], hours: [18]),
        .init(text: "physics midterm december 9 at 8am", kinds: [.event], hours: [8]),
        .init(text: "read for 20 minutes every night", kinds: [.habit], hours: [nil]),
        .init(text: "email professor about the lab report and order string reel", kinds: [.task, .task]),
        .init(text: "team meeting tomorrow at 10", kinds: [.event], hours: [10]),
        .init(text: "finish the investor update by tonight, it's going to take an hour", kinds: [.task]),
        .init(text: "footwork drills every weekday", kinds: [.habit], hours: [nil]),
        .init(text: "lunch with Sam at Tartine tomorrow at noon", kinds: [.event], hours: [12]),
        .init(text: "restring three rackets saturday", kinds: [.task]),
        .init(text: "take out the trash tonight and remind me to water the plants tomorrow morning", kinds: [.task, .reminder]),
        .init(text: "call with the recruiter thursday 2pm", kinds: [.event], hours: [14]),
        .init(text: "practice SAT math 30 minutes daily", kinds: [.habit], hours: [nil]),
        .init(text: "submit FTC sponsor form by friday 11:59pm", kinds: [.task], hours: [23]),
        .init(text: "pay phone bill; renew passport; book flights for december", kinds: [.task, .task, .task]),
        .init(text: "doctor appointment next tuesday at 9am", kinds: [.event], hours: [9]),
        .init(text: "remind me in 30 minutes to check the oven", kinds: [.reminder]),
        .init(text: "meditate every morning", kinds: [.habit], hours: [nil]),
        .init(text: "ship the onboarding fix, it's urgent, about two hours", kinds: [.task]),
    ]

    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_MODEL_TESTS"] == "1"))
    func goldenCaptures() async throws {
        try #require(CaptureLLM.isAvailable, "Apple Intelligence model not available: \(CaptureLLM.status)")
        let passed = try await score { text in
            let session = CaptureLLM.warm()
            try await Task.sleep(for: .seconds(2))        // the user talking while the pill is open
            return { try await CaptureLLM.generate(text, session: session) }
        }
        #expect(passed >= 18)
    }

    /// Local Qwen path. Needs the weights (Settings → Agents → Download) and mlx.metallib next to the test binary:
    /// cp build/mlx.metallib .build/debug/CosmoPackageTests.xctest/Contents/MacOS/
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_MODEL_TESTS"] == "1" && LocalModel.isDownloaded))
    func goldenCapturesQwen() async throws {
        try await LocalModel.shared.download()     // load once; each case is then a warm call
        let passed = try await score { text in { try await CaptureLLM.qwenGenerate(text) } }
        #expect(passed >= 18)
    }

    /// Runs every case; `prepare` does per-case warm-up (untimed) and returns the timed call.
    private func score(_ prepare: (String) async throws -> () async throws -> [CaptureLLM.Item]) async throws -> Int {
        var passed = 0
        func peakRSSMB() -> Int { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Int(u.ru_maxrss) / 1_048_576 }
        let rssBefore = peakRSSMB()
        for c in Self.cases {
            let call = try await prepare(c.text)
            let t0 = ContinuousClock.now
            let items = try await call()
            let ms = Int((ContinuousClock.now - t0) / .milliseconds(1))
            let ps = CaptureLLM.map(items, raw: c.text, now: .now)
            let hours = ps.map { $0.dueAt.map { Calendar.current.component(.hour, from: $0) } }
            let ok = ps.map(\.kind) == c.kinds && (c.hours.isEmpty || hours == c.hours)
            if ok { passed += 1 }
            print("\(ok ? "PASS" : "FAIL") \(ms)ms \(c.text)\n     → \(ps.map { "\($0.kind.rawValue):\($0.title)@\(hours[ps.firstIndex(of: $0)!].map(String.init) ?? "-")" })")
        }
        print("GOLDEN \(passed)/\(Self.cases.count)  peak RSS \(rssBefore)MB → \(peakRSSMB())MB")
        return passed
    }
}
