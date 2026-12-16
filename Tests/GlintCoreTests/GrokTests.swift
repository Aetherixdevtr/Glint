import Foundation
import Testing
@testable import GlintCore

struct GrokTests {
    let now = Date(timeIntervalSince1970: 1000)
    let accountFile = "onqw4zbomnwgszlooqxhg3djmnss4yldmnxxk3tufzzwc3lqnrss453fmvvwy6jnovzwcz3ffzrwcy3imu.blob"
    let teamFile = "onqw4zbomnwgszlooqxhg3djmnss4yldmnxxk3tufzzwc3lqnrss45dfmfws4mjsgmxhozlfnnwhsllvonqwozjomnqwg2df.blob"
    let json = """
    {"schemaVersion":3,"value":{"kind":"present","selectedTeamId":null,"expiresAtMs":1100000,
    "reading":{"readAtMs":950000,"usage":{"percentUsed":12.5,"hasNonZeroIncludedLimit":true,"nextResetMs":2000000}}}}
    """

    @Test func permissionRequiresGrokAndExplicitDesktopChoice() throws {
        let name = "glint.tests." + UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: name))
        defer { prefs.removePersistentDomain(forName: name) }
        prefs.set(true, forKey: ServicePrivacy.key(.cursor))
        #expect(ServicePrivacy.grokSource(domain: name) == nil)
        prefs.set(true, forKey: ServicePrivacy.key(.grok))
        #expect(ServicePrivacy.grokSource(domain: name) == .agentHost)
        prefs.set("unknown", forKey: ServicePrivacy.grokSourceKey)
        #expect(ServicePrivacy.grokSource(domain: name) == nil)
        prefs.set("automatic", forKey: ServicePrivacy.grokSourceKey)
        #expect(ServicePrivacy.grokSource(domain: name) == .automatic)
        prefs.set(false, forKey: ServicePrivacy.key(.grok))
        #expect(ServicePrivacy.grokSource(domain: name) == nil)
    }

    @Test func fallbackHonorsSourceAndRevocation() {
        let zero = Reading(time: now, limits: [Limit(id: "plan", title: "Plan", remaining: 0, reset: nil)])
        var calls: [String] = []
        var cancelled = false
        func run(_ mode: GrokSource, agent: Reading? = nil, revoke: Bool = false) -> GrokSample? {
            calls.removeAll()
            return mode.resolve(agent: {
                calls.append("agent")
                cancelled = revoke
                return agent
            }, desktop: {
                calls.append("desktop")
                return .desktop(zero, account: 1)
            }, cancelled: { cancelled })
        }
        #expect(run(.automatic, agent: zero)?.reading?.compact(at: now) == 0)
        #expect(calls == ["agent"])
        #expect(run(.automatic)?.reading != nil)
        #expect(calls == ["agent", "desktop"])
        #expect(run(.desktop)?.reading != nil)
        #expect(calls == ["desktop"])
        #expect(run(.agentHost) == nil)
        #expect(calls == ["agent"])
        #expect(run(.automatic, revoke: true) == nil)
        #expect(calls == ["agent"])
    }

    private func directory() throws -> URL {
        let url = URL(fileURLWithPath: "/private/tmp", isDirectory: true).appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        return url
    }

    private func write(_ content: String, to url: URL) throws {
        try Data(content.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    @Test func expiryNeverExtendsWhenCacheIsReadAgain() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try write(json, to: dir.appendingPathComponent(accountFile))
        let reading = try #require(GrokDesktopCache.read(in: dir, now: now, cancelled: { false })?.reading)
        #expect(reading.time == Date(timeIntervalSince1970: 950))
        #expect(reading.current(at: now).first?.remaining == 87.5)
        let later = now.addingTimeInterval(100)
        let old = try #require(GrokDesktopCache.read(in: dir, now: later, cancelled: { false })?.reading)
        #expect(old.compact(at: later) == nil)
        #expect(old.lastKnown(at: later).first?.percent == 88)
        #expect(old.lastKnown(at: now.addingTimeInterval(1000)).isEmpty)
        #expect(GrokDesktopCache.read(in: dir, now: now, cancelled: { true }) == nil)
    }

    @Test func rejectsUnrelatedFilesLinksAndMultipleAccounts() throws {
        let dir = try directory()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: dir) }
        let other = dir.appendingPathComponent("unrelated.blob")
        let file = dir.appendingPathComponent(accountFile)
        try write(json, to: other)
        func sample() -> GrokSample? { GrokDesktopCache.read(in: dir, now: now, cancelled: { false }) }
        #expect(sample() == nil)
        try fm.createSymbolicLink(at: file, withDestinationURL: other)
        #expect(sample() == nil)
        try fm.removeItem(at: file)
        try fm.linkItem(at: other, to: file)
        #expect(sample() == nil)
        try fm.removeItem(at: file)
        try write(json.replacingOccurrences(of: "null", with: "123"), to: dir.appendingPathComponent(teamFile))
        #expect(sample()?.reading != nil)
        try write(json, to: file)
        guard case .ambiguous = sample() else { Issue.record("Multiple accounts must hide the quota"); return }
    }

    @Test func rejectsPublicOrOversizedRecordsAndLinkedDirectories() throws {
        let fm = FileManager.default
        let dir = try directory()
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent(accountFile)
        try write(json, to: file)
        let link = dir.appendingPathComponent("linked")
        try fm.createSymbolicLink(at: link, withDestinationURL: dir)
        #expect(GrokDesktopCache.read(in: link, now: now, cancelled: { false }) == nil)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(GrokDesktopCache.read(in: dir, now: now, cancelled: { false }) == nil)
        try write(json + String(repeating: " ", count: 32768), to: file)
        #expect(GrokDesktopCache.read(in: dir, now: now, cancelled: { false }) == nil)
    }

    @Test func rejectsUnknownMalformedEmptyOrExpiredRecords() throws {
        let dir = try directory()
        defer { try? FileManager.default.removeItem(at: dir) }
        for (key, replacement) in [("present", "absent"), ("3,", "4,"), ("true", "false"),
                                   ("12.5", "null"), ("12.5", "true"), ("12.5", "101"),
                                   ("2000000", "1000000"), ("950000", "1050000")] {
            try write(json.replacingOccurrences(of: key, with: replacement), to: dir.appendingPathComponent(accountFile))
            #expect(GrokDesktopCache.read(in: dir, now: now, cancelled: { false }) == nil)
        }
    }
}
