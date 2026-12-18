import Foundation
import Testing
@testable import GlintCore

struct ClaudeUsageTests {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    func stream(_ rows: String) -> Data {
        Data("""
        {"type":"system","subtype":"init"}
        {"type":"assistant","usage_report":{"rate_limits":{"limits":[\(rows)]}}}
        {"type":"result","is_error":false}
        """.utf8)
    }

    @Test func translatesOnlyPlanMetersAndNeverStoresMessages() throws {
        let data = stream(#"""
        {"kind":"session","percent":35.5,"resets_at":"2023-11-15T06:00:00.000Z"},{"kind":"weekly_all","percent":100,"resets_at":null},{"kind":"weekly_scoped","percent":8,"resets_at":null}
        """#)
        let result = try #require(ClaudeUsage.parse(data, now: now))
        #expect(result.limits.map(\.id) == ["five_hour","seven_day"])
        #expect(result.limits.map(\.remaining) == [64.5,0])
        #expect(result.limits[0].reset != nil && result.limits[1].reset == nil)
        #expect(result.current(at: now.addingTimeInterval(900)).isEmpty)
    }

    @Test func rejectsAmbiguousInvalidExpiredAndErrorReports() {
        let valid = #"{"kind":"session","percent":0,"resets_at":null}"#
        #expect(ClaudeUsage.parse(stream(valid), now: now)?.limits.first?.remaining == 100)
        for row in ["", valid + "," + valid, #"{"kind":"session","percent":true,"resets_at":null}"#,
                    #"{"kind":"session","percent":101,"resets_at":null}"#,
                    #"{"kind":"weekly_all","percent":2,"resets_at":"2020-01-01T00:00:00Z"}"#,
                    #"{"kind":"session","percent":0,"resets_at":"wrong"}"#] {
            #expect(ClaudeUsage.parse(stream(row), now: now) == nil)
        }
        #expect(ClaudeUsage.parse(stream(valid) + Data("\n{\"is_error\":true}".utf8), now: now) == nil)
        #expect(ClaudeUsage.parse(Data(#"{"usage_report":{"rate_limits":null}}"#.utf8)) == nil)
        #expect(ClaudeUsage.parse(Data("usage: 42%".utf8)) == nil)
    }

    @Test func consentAndCooldownAreIndependentOfStatusLine() throws {
        let domain = "glint.tests." + UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: domain))
        defer { prefs.removePersistentDomain(forName: domain) }
        prefs.set(true, forKey: ServicePrivacy.key(.claude))
        #expect(ServicePrivacy.claudeSource(domain: domain) == .cli)
        var state = ClaudeQuotaState()
        #expect(!state.needsUsage(for: .usage, now: now, lastAttempt: nil))
        state.updateDesktop(nil, now: now)
        for mode in [ClaudeSource.automatic, .desktop, .cli] {
            #expect(!state.needsUsage(for: mode, now: now, lastAttempt: nil))
        }
        prefs.set("usage", forKey: ServicePrivacy.claudeSourceKey)
        #expect(ServicePrivacy.claudeSource(domain: domain) == .usage)
        #expect(state.needsUsage(for: .usage, now: now, lastAttempt: nil))
        #expect(!state.needsUsage(for: .usage, now: now.addingTimeInterval(299), lastAttempt: now))
        #expect(state.needsUsage(for: .usage, now: now.addingTimeInterval(300), lastAttempt: now))
        prefs.set(false, forKey: ServicePrivacy.key(.claude))
        #expect(ServicePrivacy.claudeSource(domain: domain) == nil)
    }

    @Test func desktopWinsWithoutMergingPeriods() throws {
        var state = ClaudeQuotaState()
        let reading = try #require(ClaudeUsage.parse(stream(#"{"kind":"session","percent":42,"resets_at":null}"#), now: now))
        state.updateDesktop(nil, now: now)
        state.updateUsage(reading)
        #expect(state.current(for: .usage, now: now)?.source == .usage)
        #expect(state.current(for: .automatic, now: now) == nil)
        let desktop = Reading(time: now, limits: [Limit(id:"seven_day", title:"Week", remaining: 3, reset: nil)])
        state.updateDesktop(.init(reading: desktop, file: URL(fileURLWithPath: "/fixture"), account: 9), now: now)
        #expect(!state.needsUsage(for: .usage, now: now, lastAttempt: nil))
        #expect(state.current(for: .usage, now: now)?.reading.limits == desktop.limits)
        state.updateDesktop(nil, now: now)
        state.updateCLI(Reading(time: now.addingTimeInterval(1), limits: desktop.limits))
        #expect(!state.needsUsage(for: .usage, now: now.addingTimeInterval(2), lastAttempt: nil))
    }

    @Test func unsupportedToolsNeverReceivePrompt() {
        for version in ["2.1.241 (Claude Code)", "invalid", "2.1.352 other"] {
            #expect(!ClaudeUsage.supported(Data(version.utf8)))
        }
        #expect(ClaudeUsage.supported(Data("2.1.340 (Claude Code)\n".utf8)))
        #expect(ClaudeUsage.supported(Data("2.1.352 (Claude Code)".utf8)))
    }
}
