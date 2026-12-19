import Foundation
import Testing
@testable import GlintCore

struct ProviderConnectionTests {
    private let executable = URL(fileURLWithPath: "/Applications/Example's Tools/Glint.app/Contents/MacOS/Glint")

    @Test func preserveExistingHooksAndRevokeOnlyOurs() throws {
        let existing = Data(#"{"other":true,"hooks":{"Stop":[{"hooks":[{"command":"existing"}]}],"custom":[]}}"#.utf8)
        for provider in [Assistant.claude, .codex, .cursor, .antigravity] {
            let integration = ProviderConnection.activity(provider)
            let merged = try #require(try integration.edit(existing, enabled: true, executable: executable))
            let text = String(decoding: merged, as: UTF8.self)
            #expect(text.contains(" --glint-activity " + provider.rawValue))
            #expect(text.contains("existing"))
            #expect(try integration.edit(merged, enabled: true, executable: executable) == merged)
            let removed = try #require(try integration.edit(merged, enabled: false, executable: executable))
            let plain = String(decoding: removed, as: UTF8.self)
            #expect(plain.contains("existing"))
            #expect(plain.contains("custom"))
            #expect(!plain.contains("glint-activity"))
        }
    }

    @Test func codexNamesAllHandlersWithoutDuplicatingLegacyEntries() throws {
        typealias Object = [String: Any]
        let connection = ProviderConnection.activity(.codex)
        let command = try connection.activityCommand(executable: executable)
        let legacy: Object = ["hooks": [["command": command, "type": "command", "timeout": 2] as Object]]
        let other: Object = ["hooks": [["command": "other", "type": "command", "timeout": 2] as Object]]
        let events = try connection.events(for: .codex)
        let handlers = Dictionary(uniqueKeysWithValues: events.map { ($0, [other, legacy]) })
        let data = try JSONSerialization.data(withJSONObject: ["hooks": handlers])
        #expect(try connection.edit(data, enabled: true, executable: executable, preserveLegacyNames: true) == data)
        let updated = try #require(try connection.edit(data, enabled: true, executable: executable))
        #expect(try connection.edit(updated, enabled: true, executable: executable) == updated)
        let root = try #require(try JSONSerialization.jsonObject(with: updated) as? [String: [String: [Object]]])
        for event in events {
            let rows = try #require(root["hooks"]?[event])
            #expect(rows.count == 2)
            #expect((rows.first as? NSDictionary)?.isEqual(to: other) == true)
            let item = try #require((rows.last?["hooks"] as? [Object])?.first)
            #expect(item["statusMessage"] as? String == "Glint")
            #expect(item["command"] as? String == command)
        }
        for version in [data, updated] {
            let removed = try #require(try connection.edit(version, enabled: false, executable: executable))
            let remaining = try #require(try JSONSerialization.jsonObject(with: removed) as? [String: [String: [Object]]])
            for event in events {
                #expect((remaining["hooks"]?[event] as? NSArray)?.isEqual(to: [other]) == true)
            }
        }
    }

    @Test func noClobberOrInvalidConfiguration() throws {
        let status = ProviderConnection.claudeStatus
        let existing = Data(#"{"statusLine":{"type":"command","command":"my-status"}}"#.utf8)
        for enabled in [true, false] {
            #expect(throws: ProviderConnection.Failure.occupied) {
                try status.edit(existing, enabled: enabled, executable: executable)
            }
        }
        for json in ["{broken", "[]", #"{"hooks":"other"}"#, #"{"hooks":{"Stop":{}}}"#] {
            #expect(throws: ProviderConnection.Failure.unknownFormat) {
                try ProviderConnection.activity(.codex).edit(Data(json.utf8), enabled: true, executable: executable)
            }
        }
        let data = try #require(try status.edit(nil, enabled: true, executable: executable))
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: [String: String]])
        #expect(root["statusLine"]?["command"] == "'/Applications/Example'\\''s Tools/Glint.app/Contents/MacOS/Glint' --claude-status")
    }

    @Test func optInRequiredForEachService() throws {
        let domain = "glint.tests." + UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: domain))
        defer { prefs.removePersistentDomain(forName: domain) }
        prefs.set(true, forKey: ServicePrivacy.key(.codex))
        #expect(!ServicePrivacy.permitsActivity(.codex, domain: domain))
        prefs.set(true, forKey: ServicePrivacy.activityKey(.codex))
        #expect(ServicePrivacy.permitsActivity(.codex, domain: domain))
        #expect(!ServicePrivacy.permitsActivity(.claude, domain: domain))
        prefs.set(false, forKey: ServicePrivacy.key(.codex))
        #expect(!ServicePrivacy.permitsActivity(.codex, domain: domain))
    }

    @Test func settingsUpdatesStayInsideSelectedHome() throws {
        let fm = FileManager.default
        let home = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: home) }
        let command = ProviderConnection.activity(.claude)
        let file = home.appendingPathComponent(command.path)
        try command.apply(enabled: true, home: home, executable: executable)
        try ProviderConnection.claudeStatus.apply(enabled: true, home: home, executable: executable)
        try command.apply(enabled: false, home: home, executable: executable)
        let json = try String(contentsOf: file, encoding: .utf8)
        #expect(json.contains("--claude-status"))
        #expect(!json.contains("--glint-activity"))
        let target = home.appendingPathComponent("original")
        try fm.moveItem(at: file, to: target)
        try fm.createSymbolicLink(at: file, withDestinationURL: target)
        #expect(throws: ProviderConnection.Failure.unsafeFile) {
            try command.apply(enabled: true, home: home, executable: executable)
        }
        #expect(try String(contentsOf: target, encoding: .utf8) == json)
    }

    @Test func backgroundWorkWinsOverFocusAndTerminalFlashes() {
        var state = Dashboard(selected: .codex, asOf: .now)
        let recent: [Assistant] = [.cursor, .codex, .claude]
        state.update(id: "a", assistant: .claude, activity: .working)
        state.update(id: "b", assistant: .codex, activity: .done)
        #expect(state.foremost(preference: recent)?.service == .claude)
        state.update(id: "c", assistant: .cursor, activity: .waiting)
        #expect(state.foremost(preference: recent)?.service == .cursor)
        state.removeTasks(for: .cursor)
        #expect(state.foremost(preference: recent)?.service == .claude)
    }
}
