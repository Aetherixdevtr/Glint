import Foundation

@main
enum MigrationFixture {
    private static func expect(_ condition: Bool, _ message: String) {
        if !condition {
            fputs("FAIL: \(message)\n", stderr)
            exit(1)
        }
    }

    #if V01_WRITER
    static func main() throws {
        guard CommandLine.arguments.count == 4 else {
            fputs("Usage: v01-writer <home> <domain> <old-executable>\n", stderr)
            exit(2)
        }
        let fm = FileManager.default
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let domain = CommandLine.arguments[2]
        let oldExecutable = URL(fileURLWithPath: CommandLine.arguments[3])

        guard let prefs = UserDefaults(suiteName: domain) else {
            fputs("FAIL: Could not create isolated UserDefaults suite.\n", stderr)
            exit(1)
        }

        // 1. Write representative v0.1 preferences using the v0.1 codebase (no v0.2 keys or source overrides).
        prefs.set(true, forKey: "showLimit")
        prefs.set(true, forKey: "glassPanel")
        prefs.set(true, forKey: "quotaNotifications")
        NotchEffect.neon.save(to: prefs)
        for service in [Assistant.codex, .claude, .antigravity, .grok] {
            prefs.set(true, forKey: ServicePrivacy.key(service))
        }
        for service in [Assistant.codex, .claude] {
            prefs.set(true, forKey: ServicePrivacy.activityKey(service))
        }
        prefs.synchronize()

        // 2. Seed pre-existing third-party hooks inside the isolated /private/tmp home directory.
        let claudeFile = home.appendingPathComponent(".claude/settings.json")
        let codexFile = home.appendingPathComponent(".codex/hooks.json")
        let cursorFile = home.appendingPathComponent(".cursor/hooks.json")
        for file in [claudeFile, codexFile, cursorFile] {
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
        }
        try Data(#"{"hooks":{"Stop":[{"hooks":[{"command":"keep-claude"}]}]}}"#.utf8).write(to: claudeFile)
        try Data(#"{"hooks":{"Stop":[{"hooks":[{"command":"keep-codex"}]}]}}"#.utf8).write(to: codexFile)
        try Data(#"{"version":1,"hooks":{"stop":[{"command":"keep-cursor"}]}}"#.utf8).write(to: cursorFile)
        for file in [claudeFile, codexFile, cursorFile] {
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }

        // 3. Install real v0.1 ProviderConnection hooks and Claude status line at oldExecutable.
        try ProviderConnection.claudeStatus.apply(enabled: true, home: home, executable: oldExecutable)
        for service in Assistant.allCases where ActivityBridge.supports(service) {
            try ProviderConnection.activity(service).apply(enabled: true, home: home, executable: oldExecutable)
        }
    }
    #else
    static func main() throws {
        guard CommandLine.arguments.count == 5 else {
            fputs("Usage: v02-verifier <home> <domain> <old-executable> <new-executable>\n", stderr)
            exit(2)
        }
        let fm = FileManager.default
        let home = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let domain = CommandLine.arguments[2]
        let oldExecutable = URL(fileURLWithPath: CommandLine.arguments[3])
        let newExecutable = URL(fileURLWithPath: CommandLine.arguments[4])

        guard let prefs = UserDefaults(suiteName: domain) else {
            fputs("FAIL: Could not open isolated UserDefaults suite.\n", stderr)
            exit(1)
        }
        defer { prefs.removePersistentDomain(forName: domain) }

        // 1. Verify v0.1 preferences survive intact in v0.2 and new v0.2 opt-ins default to OFF.
        expect(prefs.bool(forKey: "showLimit"), "showLimit should remain enabled")
        expect(prefs.bool(forKey: "glassPanel"), "glassPanel should remain enabled")
        expect(prefs.bool(forKey: "quotaNotifications"), "quotaNotifications should remain enabled")
        expect(NotchEffect.load(from: prefs) == .neon, "NotchEffect should preserve v0.1 selection")
        expect(!prefs.bool(forKey: "lowQuotaNotifications"), "lowQuotaNotifications must default to OFF")
        expect(!prefs.bool(forKey: "checkGlintUpdates"), "checkGlintUpdates must default to OFF")

        // Legacy consent without explicit source keys must stay narrow (CLI/agent-host only, never silently Desktop).
        expect(ServicePrivacy.permits(.codex, domain: domain), "Codex consent should remain granted")
        expect(ServicePrivacy.permitsActivity(.codex, domain: domain), "Codex activity consent should remain granted")
        expect(!ServicePrivacy.permitsActivity(.cursor, domain: domain), "Cursor activity must remain disabled")
        expect(ServicePrivacy.claudeSource(domain: domain) == .cli, "Legacy Claude consent must default to CLI only")
        expect(ServicePrivacy.antigravitySource(domain: domain) == .cli, "Legacy Antigravity consent must default to CLI only")
        expect(ServicePrivacy.grokSource(domain: domain) == .agentHost, "Legacy Grok consent must default to agentHost only")

        // 2. Verify v0.1-written hook files and Claude statusLine are recognized at oldExecutable without mutation.
        let claudeFile = home.appendingPathComponent(".claude/settings.json")
        let codexFile = home.appendingPathComponent(".codex/hooks.json")
        let cursorFile = home.appendingPathComponent(".cursor/hooks.json")
        let antigravityFile = home.appendingPathComponent(ProviderConnection.activity(.antigravity).path)

        let beforeClaude = try Data(contentsOf: claudeFile)
        let beforeCodex = try Data(contentsOf: codexFile)
        let beforeCursor = try Data(contentsOf: cursorFile)

        expect(try ProviderConnection.claudeStatus.installed(home: home, executable: oldExecutable),
               "Claude status line written by v0.1 should be recognized at same path")
        for service in [Assistant.codex, .claude, .cursor] {
            expect(try ProviderConnection.activity(service).installed(home: home, executable: oldExecutable),
                   "\(service.rawValue) hooks written by v0.1 should be recognized at same path")
        }
        do {
            let before = try Data(contentsOf: antigravityFile)
            expect(try ProviderConnection.activity(.antigravity).installed(home: home, executable: oldExecutable),
                   "Antigravity hooks written by v0.1 should be recognized at same path")
            expect(try Data(contentsOf: antigravityFile) == before, "Antigravity hooks changed")
        }
        expect(try Data(contentsOf: claudeFile) == beforeClaude, "Checking connections must not modify Claude settings")
        expect(try Data(contentsOf: codexFile) == beforeCodex, "Checking connections must not modify Codex hooks")
        expect(try Data(contentsOf: cursorFile) == beforeCursor, "Checking connections must not modify Cursor hooks")

        // 3. Explicitly verify unnamed legacy Codex hooks compatibility in an isolated /private/tmp home.
        let legacyHome = URL(fileURLWithPath: "/private/tmp")
            .appendingPathComponent("glint-legacy-codex-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: legacyHome.appendingPathComponent(".codex"), withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: legacyHome.path)
        defer { try? fm.removeItem(at: legacyHome) }

        let legacyCodexFile = legacyHome.appendingPathComponent(".codex/hooks.json")
        let codexCmd = try ProviderConnection.activity(.codex).activityCommand(executable: oldExecutable)
        let codexEvents = try ProviderConnection.activity(.codex).events(for: .codex)
        var legacyHandlers: [String: [[String: Any]]] = [:]
        for event in codexEvents {
            var rows: [[String: Any]] = []
            if event == "Stop" { rows.append(["hooks": [["command": "keep-codex"]]]) }
            rows.append(["hooks": [["type": "command", "command": codexCmd, "timeout": 2]]])
            legacyHandlers[event] = rows
        }
        let legacyData = try JSONSerialization.data(
            withJSONObject: ["hooks": legacyHandlers],
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try legacyData.write(to: legacyCodexFile)
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: legacyCodexFile.path)

        expect(try ProviderConnection.activity(.codex).installed(home: legacyHome, executable: oldExecutable),
               "Unnamed legacy Codex hooks must be recognized without rewriting")
        expect(try Data(contentsOf: legacyCodexFile) == legacyData,
               "Checking unnamed legacy Codex hooks must not modify the file")
        try ProviderConnection.activity(.codex).apply(enabled: true, home: legacyHome, executable: oldExecutable)
        let upgradedLegacyCodex = try String(contentsOf: legacyCodexFile, encoding: .utf8)
        expect(upgradedLegacyCodex.contains("keep-codex"), "Legacy Codex upgrade must preserve third-party hooks")
        expect(upgradedLegacyCodex.contains("\"statusMessage\"") && upgradedLegacyCodex.contains("\"Glint\""),
               "Legacy Codex upgrade should add statusMessage")

        // 4. Relocated app path (e.g. /Applications -> ~/Applications): never silently clobber old statusLine.
        do {
            let installed = try ProviderConnection.claudeStatus.installed(home: home, executable: newExecutable)
            expect(!installed, "Relocated app must not claim old statusLine path")
        } catch ProviderConnection.Failure.occupied {
            // Existing status line belongs to the old executable.
        }
        do {
            try ProviderConnection.claudeStatus.apply(enabled: true, home: home, executable: newExecutable)
            expect(false, "Relocated Claude statusLine must fail with .occupied instead of overwriting")
        } catch ProviderConnection.Failure.occupied {
            // Expected protective refusal.
        }

        // Explicit disconnect with old path + reconnect with new path preserves third-party entries.
        try ProviderConnection.claudeStatus.apply(enabled: false, home: home, executable: oldExecutable)
        try ProviderConnection.claudeStatus.apply(enabled: true, home: home, executable: newExecutable)
        expect(try ProviderConnection.claudeStatus.installed(home: home, executable: newExecutable),
               "Claude status line reconnect at new path failed")
        for service in [Assistant.codex, .claude, .cursor, .antigravity] {
            try ProviderConnection.activity(service).apply(enabled: false, home: home, executable: oldExecutable)
            try ProviderConnection.activity(service).apply(enabled: true, home: home, executable: newExecutable)
            expect(try ProviderConnection.activity(service).installed(home: home, executable: newExecutable),
                   "\(service.rawValue) reconnect at new path failed")
        }

        let finalClaude = try String(contentsOf: claudeFile, encoding: .utf8)
        let finalCodex = try String(contentsOf: codexFile, encoding: .utf8)
        let finalCursor = try String(contentsOf: cursorFile, encoding: .utf8)
        expect(finalClaude.contains("keep-claude"), "Third-party Claude hook must survive migration")
        expect(finalCodex.contains("keep-codex"), "Third-party Codex hook must survive migration")
        expect(finalCursor.contains("keep-cursor"), "Third-party Cursor hook must survive migration")
        expect(!finalClaude.contains("'/Applications/Glint.app/Contents/MacOS/Glint'"), "Old Claude path should be removed")
        expect(!finalCodex.contains("'/Applications/Glint.app/Contents/MacOS/Glint'"), "Old Codex path should be removed")
        expect(finalCodex.contains("\"statusMessage\"") && finalCodex.contains("\"Glint\""),
               "Updated Codex hooks should include statusMessage")

        // 5. Verify v0.2 LowQuotaHistory does not emit false alerts on first observation or without confirmed account.
        let now = Date(timeIntervalSince1970: 1_797_580_800)
        let reset = now.addingTimeInterval(3600)
        let lowReading = Reading(time: now, limits: [Limit(id: "five_hour", title: "5 saatlik", remaining: 10, reset: reset)])
        var history = LowQuotaHistory()
        expect(history.observe(lowReading, at: now, enabled: true).isEmpty,
               "Unconfirmed account must never emit low-quota alert")
        history.updateAccount(42)
        expect(history.observe(lowReading, at: now, enabled: true).isEmpty,
               "First observation below threshold must not emit retroactive alert")

        print("Real v0.1 (5543d415) -> v0.2 isolated migration fixture passed.")
    }
    #endif
}
