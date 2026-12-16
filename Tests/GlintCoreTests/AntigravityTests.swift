import Foundation
@testable import GlintCore
import Testing

struct AntigravityTests {
    @Test func automaticOnlyFallsBackWhenDesktopIsUnavailable() async {
        let sample = Reading(time: Date(), limits: [Limit(id: "weekly", title: "Haftalık", remaining: 0, reset: nil)])
        var tried: [AntigravitySource] = []
        let desktop = await AntigravitySource.automatic.firstAvailable { source in
            tried.append(source)
            return sample
        }
        #expect(tried == [.desktop])
        #expect(desktop?.1 == .desktop)
        tried.removeAll()
        let fallback = await AntigravitySource.automatic.firstAvailable { source in
            tried.append(source)
            return source == .cli ? sample : nil
        }
        #expect(tried == [.desktop, .cli])
        #expect(fallback?.1 == .cli)
        tried.removeAll()
        let offline = await AntigravitySource.desktop.firstAvailable { source in
            tried.append(source)
            return nil
        }
        #expect(tried == [.desktop])
        #expect(offline == nil)
    }

    @Test func automaticModeNeedsExplicitConsent() throws {
        let domain = "glint.tests." + UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: domain))
        defer { prefs.removePersistentDomain(forName: domain) }
        let key = ServicePrivacy.key(.antigravity)
        #expect(ServicePrivacy.antigravitySource(domain: domain) == nil)
        prefs.set(true, forKey: key)
        #expect(ServicePrivacy.antigravitySource(domain: domain)?.order == [.cli])
        prefs.set("automatic", forKey: ServicePrivacy.antigravitySourceKey)
        #expect(ServicePrivacy.antigravitySource(domain: domain)?.order == [.desktop, .cli])
        prefs.set("desktop", forKey: ServicePrivacy.antigravitySourceKey)
        #expect(ServicePrivacy.antigravitySource(domain: domain)?.order == [.desktop])
        prefs.set(false, forKey: key)
        #expect(ServicePrivacy.antigravitySource(domain: domain) == nil)
    }

    @Test func onlyPrivateUnambiguousRegistrationIsAccepted() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent("hub_1234.json")
        func write(_ value: String) throws {
            try Data(value.utf8).write(to: file)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        let fixture = #"{"pid":222,"httpPort":54321,"csrfToken":"fixture"}"#
        try write(fixture)
        #expect(AntigravityDesktop.registration(in: dir)?.httpPort == 54321)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        #expect(AntigravityDesktop.registration(in: dir) == nil)
        for invalid in [#"{"pid":0,"httpPort":54000,"csrfToken":"fixture"}"#,
                        #"{"pid":2,"httpPort":70000,"csrfToken":"fixture"}"#,
                        #"{"pid":2,"httpPort":54321,"csrfToken":"a\nb"}"#,
                        String(repeating: "x", count: 4097)] {
            try write(invalid)
            #expect(AntigravityDesktop.registration(in: dir) == nil)
        }
        try write(fixture)
        let second = dir.appendingPathComponent("hub_5678.json")
        try fm.copyItem(at: file, to: second)
        #expect(AntigravityDesktop.registration(in: dir) == nil)
        try fm.removeItem(at: second)
        let other = dir.appendingPathComponent("other")
        try fm.moveItem(at: file, to: other)
        try fm.createSymbolicLink(at: file, withDestinationURL: other)
        #expect(AntigravityDesktop.registration(in: dir) == nil)
    }

    @Test func groupedDesktopResponseAndSnapshotLifetime() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let data = Data("""
        {"response":{"groups":[
          {"displayName":"Gemini Models","buckets":[
            {"bucketId":"gemini-weekly","remainingFraction":0.25,"window":"5h","resetTime":"1970-01-01T02:00:00Z"},
            {"bucketId":"gemini-5h","remainingFraction":0.9,"resetTime":"1970-01-01T01:00:00Z"}]},
          {"displayName":"Claude and GPT","buckets":[
            {"bucketId":"3p-weekly","remainingFraction":1},
            {"bucketId":"3p-5h","remainingFraction":0}]}]}}
        """.utf8)
        let reading = try #require(LimitParser.parse(data, for: .antigravity, now: now))
        #expect(reading.limits.map(\.percent) == [90, 25, 0, 100])
        #expect(reading.limits.map(\.title) == ["Gemini · 5 saatlik", "Gemini · Haftalık",
                                              "Claude/GPT · 5 saatlik", "Claude/GPT · Haftalık"])
        let late = now.addingTimeInterval(900)
        #expect(reading.compact(at: late) == nil)
        #expect(reading.lastKnown(at: late).map(\.percent) == [90, 25])
        #expect(reading.lastKnown(at: Date(timeIntervalSince1970: 3600)).map(\.percent) == [25])
        #expect(reading.lastKnown(at: Date(timeIntervalSince1970: 7200)).isEmpty)
    }

    @Test func invalidDesktopValuesAreNeverDepletion() {
        for fraction in ["false", "null", "-0.1", "1.1"] {
            let json = """
            {"response":{"groups":[{"buckets":[{"bucketId":"gemini-weekly","remainingFraction":\(fraction)}]}]}}
            """
            #expect(LimitParser.parse(Data(json.utf8), for: .antigravity) == nil)
        }
    }

    @Test func quotaIdentitiesFollowModelsWhenGroupsChangeOrder() throws {
        let now = Date(timeIntervalSince1970: 1000)
        let gemini = #"{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0}]}"#
        let claude = #"{"name":"Claude and GPT","buckets":[{"window":"5h","remaining_fraction":0.70}]}"#
        func reading(_ groups: [String], at date: Date) throws -> Reading {
            let data = Data((#"{"groups":["# + groups.joined(separator: ",") + "]}").utf8)
            return try #require(LimitParser.parse(data, for: .antigravity, now: date))
        }
        let first = try reading([gemini, claude], at: now)
        let second = try reading([claude, gemini], at: now.addingTimeInterval(10))
        #expect(first.limits.map(\.id) == second.limits.reversed().map(\.id))
        var history = LimitHistory()
        #expect(history.observe(first, at: first.time, accountConfirmed: true).map { $0.1 } == [.exhausted])
        #expect(history.observe(second, at: second.time, accountConfirmed: true).isEmpty)
    }
}
