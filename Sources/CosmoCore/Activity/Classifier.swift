import Foundation

/// Activity key → on/off/neutral + category. Order: user ("This is work") and the Distracting list, then the built-in
/// rules, then the model's cached answers. Unknown keys queue for one batched model call (`AgentJob.classifier`).
public final class Classifier: @unchecked Sendable {
    public typealias Label = (verdict: Verdict, category: String)

    /// Built-in rules: bundle id or domain. Steady state, almost everything resolves here or in the cache.
    public static let rules: [String: Label] = {
        var r: [String: Label] = [:]
        for k in ["com.apple.dt.Xcode", "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "com.googlecode.iterm2",
                  "com.apple.Terminal", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "dev.zed.Zed", "com.sublimetext.4",
                  "com.jetbrains.intellij", "com.jetbrains.pycharm", "com.anthropic.claudefordesktop",
                  "github.com", "gitlab.com", "stackoverflow.com", "developer.apple.com", "docs.python.org", "claude.ai"] {
            r[k] = (.on, "Code")
        }
        for k in ["com.autodesk.fusion360", "com.autodesk.Fusion360", "cad.onshape.com", "onshape.com", "com.mcneel.rhinoceros"] {
            r[k] = (.on, "CAD")
        }
        for k in ["docs.google.com", "classroom.google.com", "instructure.com", "khanacademy.org", "collegeboard.org",
                  "bluebook.collegeboard.org", "quizlet.com", "desmos.com", "wolframalpha.com", "overleaf.com",
                  "com.apple.iWork.Pages", "com.microsoft.Word", "notion.so", "notion.id",
                  // e-textbooks
                  "bfwpub.com", "macmillanlearning.com", "pearson.com", "mheducation.com", "cengage.com", "vitalsource.com"] {
            r[k] = (.on, "School")
        }
        for k in ["youtube.com", "youtu.be", "com.google.ios.youtube"] { r[k] = (.off, "YouTube") }
        for k in ["netflix.com", "twitch.tv", "hulu.com", "disneyplus.com", "primevideo.com", "com.netflix.Netflix"] {
            r[k] = (.off, "Video")
        }
        for k in ["reddit.com", "x.com", "twitter.com", "instagram.com", "tiktok.com", "facebook.com", "threads.net"] {
            r[k] = (.off, "Social")
        }
        for k in ["com.valvesoftware.steam", "store.steampowered.com", "com.riotgames.LeagueofLegends"] { r[k] = (.off, "Games") }
        for k in ["com.tinyspeck.slackmacgap", "com.hnc.Discord", "com.apple.MobileSMS", "net.whatsapp.WhatsApp",
                  "web.whatsapp.com", "discord.com", "app.slack.com", "messenger.com", "com.apple.mail", "mail.google.com"] {
            r[k] = (.neutral, "Chat")
        }
        for k in ["app.cosmo.Cosmo", "com.apple.finder", "com.apple.systempreferences", "com.apple.loginwindow",
                  "com.apple.ScreenSaver.Engine"] {
            r[k] = (.neutral, "Other")
        }
        return r
    }()

    /// Site names browsers put in window titles, for when the address can't be read (Dia, Firefox).
    static let titleSites: [(name: String, domain: String)] = [
        ("YouTube", "youtube.com"), ("Netflix", "netflix.com"), ("Twitch", "twitch.tv"), ("Reddit", "reddit.com"),
        ("Instagram", "instagram.com"), ("TikTok", "tiktok.com"), ("Facebook", "facebook.com"), ("GitHub", "github.com"),
        ("Stack Overflow", "stackoverflow.com"), ("Google Docs", "docs.google.com"), ("Google Classroom", "classroom.google.com"),
        ("Khan Academy", "khanacademy.org"), ("Quizlet", "quizlet.com"), ("Desmos", "desmos.com"), ("Overleaf", "overleaf.com"),
        ("Notion", "notion.so"), ("Claude", "claude.ai"), ("Gmail", "mail.google.com"), ("Discord", "discord.com"),
        ("Canvas", "instructure.com"), ("Onshape", "onshape.com"), ("College Board", "collegeboard.org"),
    ]

    /// Domain (without www./m.) when there's an address; else a site named in a browser's window title (`title` is
    /// passed for browsers only); else the bundle id.
    public static func key(bundleId: String, url: String?, title: String? = nil) -> String {
        guard let url, let host = URL(string: url.contains("://") ? url : "https://\(url)")?.host()?.lowercased(), !host.isEmpty
        else { return title.flatMap { t in titleSites.first { t.localizedCaseInsensitiveContains($0.name) }?.domain } ?? bundleId }
        for prefix in ["www.", "m.", "mobile."] where host.hasPrefix(prefix) { return String(host.dropFirst(prefix.count)) }
        return host
    }

    /// Rules also match a parent domain (music.youtube.com → youtube.com, school.instructure.com → instructure.com).
    public static func rule(_ key: String) -> Label? {
        var parts = key.split(separator: ".")
        while parts.count >= 2 {
            if let r = rules[parts.joined(separator: ".")] { return r }
            parts.removeFirst()
        }
        return rules[key]
    }

    private let lock = NSLock()
    private var queue: [String: String] = [:]       // key → a sample window title, for the model
    private var asked: Set<String> = []             // queued once; never re-queued this run

    public init() {}

    /// Label for `key`, or nil (and queued for the model) when nothing knows it yet.
    public func classify(key: String, title: String, cache: [String: Classification], queue enqueue: Bool = true) -> Label? {
        if let c = cache[Self.workKey(key, title: title, scoped: true)], c.source == .user { return (c.verdict, c.category) }
        if let c = cache[key], c.source != .model { return (c.verdict, c.category) }
        if let r = Self.rule(key) { return r }
        if let c = cache[key] { return (c.verdict, c.category) }
        guard enqueue else { return nil }
        lock.withLock {
            if !asked.contains(key) {
                asked.insert(key)
                queue[key] = title
            }
        }
        return nil
    }

    public var pending: [String: String] { lock.withLock { queue } }

    /// "This is work" scope: a title on a distracting site (one lecture on YouTube), else the whole app/domain.
    public static func workKey(_ key: String, title: String, scoped: Bool? = nil) -> String {
        (scoped ?? (rule(key)?.verdict == .off)) && !title.isEmpty ? "\(key)|\(title)" : key
    }

    /// Keeps one batch's JSON well inside its token cap.
    public static let maxBatch = 20

    /// Take up to `max` queued keys for one batch call.
    public func drain(max: Int = Classifier.maxBatch) -> [String: String] {
        lock.withLock {
            let take = queue.keys.sorted().prefix(max)
            var out: [String: String] = [:]
            for k in take { out[k] = queue.removeValue(forKey: k) }
            return out
        }
    }

    /// A failed batch goes back so the next run retries it.
    private func requeue(_ batch: [String: String]) {
        lock.withLock { queue.merge(batch) { a, _ in a } }
    }

    // MARK: batch (AgentJob.classifier)

    struct Answer: Decodable { var key: String; var verdict: Verdict; var category: String }
    struct Answers: Decodable { var results: [Answer] }

    static let system = """
        You label what someone is doing on their Mac as on-task, off-task or neutral, given their open focus tasks.
        Reply with JSON only: {"results":[{"key":"...","verdict":"on|off|neutral","category":"Code|School|CAD|Chat|YouTube|Video|Social|Games|Shopping|News|Other"}]}
        One result per input key, same keys. on = plausibly helps the focus tasks or is work/school; off = entertainment,
        social media, shopping, news browsing; neutral = system, utilities, messaging.
        """

    /// One model call for everything queued. Results are cached as source=model; nothing is written on bad output.
    @discardableResult
    public func runBatch(store: Store, focus: [String], now: Date = .now,
                         generate: @Sendable (String, String) async throws -> String) async throws -> Int {
        let batch = drain()
        guard !batch.isEmpty else { return 0 }
        let lines = batch.sorted { $0.key < $1.key }.map { "- key: \($0.key) | window: \($0.value.prefix(80))" }.joined(separator: "\n")
        let prompt = "Focus tasks: \(focus.isEmpty ? "(none)" : focus.joined(separator: "; "))\nActivity:\n\(lines)"
        let answers: Answers
        do {
            answers = try await ModelJSON.decode(Answers.self) { try await generate(Self.system, prompt) }
        } catch {
            requeue(batch)
            throw error
        }
        var n = 0
        for a in answers.results where batch[a.key] != nil {
            try store.setClassification(Classification(key: a.key, verdict: a.verdict, category: a.category, source: .model, updatedAt: now))
            try store.relabelSegments(key: a.key, verdict: a.verdict, category: a.category, since: now.addingTimeInterval(-3600))
            n += 1
        }
        return n
    }
}
