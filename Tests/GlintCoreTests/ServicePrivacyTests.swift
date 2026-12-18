import Foundation
import Darwin
@testable import GlintCore
import Testing

struct ServicePrivacyTests {
    @Test func newInstallationHasNoQuotaSourcesOrTaskAccess() {
        let domain = "glint.tests.fresh." + UUID().uuidString
        for service in Assistant.allCases {
            #expect(!ServicePrivacy.permits(service, domain: domain))
            #expect(!ServicePrivacy.permitsActivity(service, domain: domain))
        }
        #expect(ServicePrivacy.claudeSource(domain: domain) == nil)
        #expect(ServicePrivacy.antigravitySource(domain: domain) == nil)
        #expect(ServicePrivacy.grokSource(domain: domain) == nil)
    }

    @Test func explicitConsentIsPerServiceAndRevocable() throws {
        let name = "glint.tests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(false, forKey: "off.Codex")
        defaults.set(true, forKey: "quotaNotifications")
        for service in Assistant.allCases {
            #expect(!ServicePrivacy.permits(service, domain: name))
        }
        defaults.set(true, forKey: ServicePrivacy.key(.codex))
        #expect(ServicePrivacy.permits(.codex, domain: name))
        #expect(!ServicePrivacy.permits(.grok, domain: name))
        defaults.set(false, forKey: ServicePrivacy.key(.codex))
        #expect(!ServicePrivacy.permits(.codex, domain: name))
    }

    @Test func workersHaveOnlyExpectedVariablesAndFixedPath() {
        for service in Assistant.allCases {
            let env = ServicePrivacy.environment(for: service)
            var allowed: Set<String> = ["HOME", "PATH", "TMPDIR", "LANG"]
            if service == .antigravity { allowed.insert("AGY_CLI_DISABLE_AUTO_UPDATE") }
            if service == .claude {
                for key in ["DISABLE_AUTOUPDATER", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] {
                    allowed.insert(key)
                    #expect(env[key] == "1")
                }
            }
            #expect(Set(env.keys) == allowed)
            #expect(env["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
        }
    }

    @Test func unrelatedSignedExecutablesAreNotQuotaTools() {
        for service in Assistant.allCases {
            #expect(ServicePrivacy.verifiedTool(URL(fileURLWithPath: "/usr/bin/true"), for: service) == nil)
        }
    }

    @Test func statusPacketDropsAllUnrelatedMetadata() throws {
        let input = Data(#"""
        {"session_id":"private-id","transcript_path":"private-path","cwd":"private-project",
         "rate_limits":{"five_hour":{"used_percentage":23,"account":"private-account"},
                        "seven_day":{"used_percentage":77,"resets_at":3000},
                        "private-period":{"used_percentage":99}}}
        """#.utf8)
        let now = Date(timeIntervalSince1970: 2000)
        let reading = try #require(LimitParser.parse(input, for: .claude, now: now))
        let packet = try #require(ClaudeBridge.packet(reading))
        #expect(!String(decoding: packet, as: UTF8.self).contains("private"))
        #expect(packet.count <= 512)
        #expect(packet.last == 10)
        let result = try #require(LimitParser.parse(packet, for: .claude, now: now))
        #expect(result.limits == reading.limits)
    }

    @Test func privatePipeCarriesNoPersistentQuota() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        #expect(ClaudeBridge.openPipe(in: dir, reader: false) == nil)
        let receiver = try #require(ClaudeBridge.openPipe(in: dir, reader: true))
        let writer = try #require(ClaudeBridge.openPipe(in: dir, reader: false))
        var info = stat()
        #expect(fstat(receiver, &info) == 0)
        #expect(info.st_mode & 0o777 == 0o600)
        #expect(info.st_mode & S_IFMT == S_IFIFO)
        let payload = Data("quota-only".utf8)
        let sent = payload.withUnsafeBytes { write(writer, $0.baseAddress, $0.count) }
        #expect(sent == payload.count)
        var bytes = [UInt8](repeating: 0, count: 32)
        let count = read(receiver, &bytes, 32)
        #expect(count == sent)
        #expect(Data(bytes.prefix(max(0, count))) == payload)
        close(writer)
        close(receiver)
        #expect(ClaudeBridge.openPipe(in: dir, reader: false) == nil)
        let path = try #require(fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).first)
        try fm.removeItem(at: path)
        try payload.write(to: path)
        #expect(ClaudeBridge.openPipe(in: dir, reader: true) == nil)
        #expect(try Data(contentsOf: path) == payload)
    }

    @Test func arbitraryGroupAndPlanNamesAreNotRetained() throws {
        let cases: [(Assistant,String)] = [
            (.grok, #"{"status":"ok","period":"private-plan","usedPercent":0}"#),
            (.antigravity, #"{"command":{"data":{"groups":[{"name":"private-project","buckets":[{"window":"private-interval","remaining_fraction":0.5}]}]}}}"#)
        ]
        for (service, text) in cases {
            let reading = try #require(LimitParser.parse(Data(text.utf8), for: service))
            let bytes = try JSONEncoder().encode(reading)
            #expect(!String(decoding: bytes, as: UTF8.self).contains("private"))
        }
    }
}
