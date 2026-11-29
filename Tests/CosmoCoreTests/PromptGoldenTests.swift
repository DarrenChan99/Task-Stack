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
        .init(text: "physics midterm december 9 at 8am", kinds: [.deadline], hours: [8]),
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

    /// The big-commitment sentence: a huge deadline with the user's own words kept as context.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_MODEL_TESTS"] == "1" && LocalModel.isDownloaded))
    func goldenBigCommitmentQwen() async throws {
        try await LocalModel.shared.download()
        let raw = "SAT Dec 5, this is huge, I'm weak at math"
        let ps = CaptureLLM.map(try await CaptureLLM.qwenGenerate(raw), raw: raw, now: .now)
        print("big commitment → \(ps.map { "\($0.kind):\($0.title) w\($0.weight) \($0.context ?? "-")" })")
        #expect(ps.count == 1)
        #expect(ps.first?.kind == .deadline && ps.first?.weight == 3)
        #expect(ps.first?.context?.lowercased().contains("math") == true)
    }

    /// Planner hints on Qwen: 2–3 short concrete actions tied to the commitment and the user's words.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_MODEL_TESTS"] == "1" && LocalModel.isDownloaded))
    func goldenPlannerHintsQwen() async throws {
        try await LocalModel.shared.download()
        let cal = Calendar.current
        let cases: [(String, Int, Int, String?, String)] = [
            ("SAT", 3, 6, "weak at math", "math"), ("Driving Test", 2, 2, nil, ""), ("APUSH Quiz: Ch 19-20", 1, 3, nil, ""),
        ]
        var good = 0
        for (title, weight, days, context, mustMention) in cases {
            let s = try Store(path: nil)
            var d = Item(kind: .deadline, title: title, estimateMin: 0, dueAt: cal.date(byAdding: .day, value: days, to: .now), weight: weight)
            d.context = context
            try s.insert(&d)
            _ = await Planner.plan(store: s, freeMin: nil) { system, prompt, thinking, maxTokens in
                try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: thinking, maxTokens: maxTokens)
            }
            let hints = try s.activeItems().first { $0.prepParentId == d.id }?.notes.split(separator: "\n").map(String.init) ?? []
            let ok = (2...3).contains(hints.count) && hints.allSatisfy { $0.split(separator: " ").count <= 8 }
                && (mustMention.isEmpty || hints.contains { $0.lowercased().contains(mustMention) })
            if ok { good += 1 }
            print("\(ok ? "✓" : "✗") \(title) → \(hints)")
        }
        #expect(good == cases.count)
    }

    /// Brief on Qwen: the plan names the Key commitments soonest first and doesn't invent new ones.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_MODEL_TESTS"] == "1" && LocalModel.isDownloaded))
    func goldenBriefQwen() async throws {
        try await LocalModel.shared.download()
        var f = CheckInBrief.Facts()
        f.weekday = 3; f.hour = 9; f.yesterdayDone = 2
        f.keys = [.init(title: "Driving Test", daysLeft: 2, blockMin: 45), .init(title: "SAT", daysLeft: 6, blockMin: 90)]
        f.top = [Item(kind: .task, title: "Essay draft")]
        f.workMin = 195; f.freeMin = 420
        let l = try #require(await CheckInBrief.phrase(f) { system, prompt in
            try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: false, maxTokens: 400)
        })
        print("plan: \(l.plan)\nlockIn: \(l.lockIn)")
        let p = l.plan.lowercased()
        let dt = try #require(p.range(of: "driving test")), sat = try #require(p.range(of: "sat"))
        #expect(dt.lowerBound < sat.lowerBound, "soonest first")
        #expect(p.contains("2 days") && p.contains("6 days"), "says when")
        #expect(l.plan.range(of: #"\d:\d\d"#, options: .regularExpression) == nil, "no invented clock times")
        #expect(l.plan.split(separator: " ").count <= 55)
        #expect(l.lockIn.split(separator: " ").count <= 22)
    }

    /// Calendar sorter on Qwen: 10 titles the rules can't place, one batch. Target ≥ 9/10 (ask counts as wrong).
    @Test(.enabled(if: ProcessInfo.processInfo.environment["RUN_MODEL_TESTS"] == "1" && LocalModel.isDownloaded))
    func goldenCalendarTriageQwen() async throws {
        let now = Date.now
        func ev(_ t: String, allDay: Bool = false, hours: Double = 1) -> CalendarEvent {
            CalendarEvent(id: t, title: t, start: now, end: now.addingTimeInterval(allDay ? 86_400 : hours * 3600), isAllDay: allDay)
        }
        let cases: [(CalendarEvent, Set<CalendarKind>)] = [
            (ev("Finish college essay draft", hours: 2), [.task]),
            (ev("Study for chem test", hours: 1.5), [.task]),
            (ev("SAT registration closes", allDay: true), [.deadline]),
            (ev("Cousin's wedding", allDay: true), [.event]),
            (ev("Car insurance payment", allDay: true), [.deadline]),
            (ev("Dentist", hours: 1), [.event]),
            (ev("Lunch with Sam", hours: 1), [.event]),
            (ev("Badminton practice", hours: 2), [.event]),
            (ev("Flight to SFO", hours: 3), [.event]),
            (ev("Return library books", allDay: true), [.task, .deadline]),
        ]
        let store = try Store(path: nil)
        let triage = CalendarTriage()
        for (e, _) in cases { #expect(CalendarTriage.rule(e) == nil, "\(e.title) is a rule case") ; _ = triage.verdict(e, cache: [:]) }
        try await LocalModel.shared.download()
        let t0 = ContinuousClock.now
        try await triage.runBatch(store: store) { system, prompt in
            try await LocalModel.shared.generate(system: system, prompt: prompt, thinking: false, maxTokens: 1000)
        }
        let verdicts = try store.calendarVerdicts()
        var passed = 0
        for (e, want) in cases {
            let got = verdicts[CalendarTriage.key(e.title)]
            let ok = got.map { want.contains($0.verdict) } ?? false
            if ok { passed += 1 }
            print("\(ok ? "✓" : "✗") \(e.title) → \(got.map { "\($0.verdict) \($0.confidence)" } ?? "missing")")
        }
        print("calendar triage golden: \(passed)/10 in \(ContinuousClock.now - t0)")
        #expect(passed >= 9)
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
