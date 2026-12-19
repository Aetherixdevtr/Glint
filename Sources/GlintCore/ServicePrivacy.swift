import Foundation
import Security

public enum ClaudeSource: String, Sendable {
    case automatic, cli, desktop, usage

    public var includesCLI: Bool { self != .desktop }
    public var includesDesktop: Bool { self != .cli }
}

public enum AntigravitySource: String, Sendable {
    case automatic, desktop, cli

    public var order: [Self] {
        self == .automatic ? [.desktop, .cli] : [self]
    }

    public func firstAvailable(_ fetch: (Self) async -> Reading?) async -> (Reading, Self)? {
        for source in order {
            guard !Task.isCancelled else { return nil }
            if let reading = await fetch(source), !Task.isCancelled { return (reading, source) }
        }
        return nil
    }
}

public enum ServicePrivacy {
    // The app and its command-line hooks must read the same installation's consent.
    public static let appDomain = Bundle.main.bundleIdentifier ?? "com.aetherix.Glint.local"

    public static func activityKey(_ service: Assistant) -> String { "consent.activity.v1." + service.rawValue }

    public static func permitsActivity(_ service: Assistant, domain: String = appDomain) -> Bool {
        let prefs = UserDefaults.standard.persistentDomain(forName: domain)
        return prefs?[key(service)] as? Bool == true && prefs?[activityKey(service)] as? Bool == true
    }

    public static let grokSourceKey = "consent.grok.source.v1"

    public static func grokSource(domain: String = appDomain) -> GrokSource? {
        let prefs = UserDefaults.standard.persistentDomain(forName: domain)
        guard prefs?[key(.grok)] as? Bool == true else { return nil }
        guard let value = prefs?[grokSourceKey] else { return .agentHost }
        return (value as? String).flatMap(GrokSource.init(rawValue:))
    }

    public static let antigravitySourceKey = "consent.antigravity.source.v1"

    public static func antigravitySource(domain: String = appDomain) -> AntigravitySource? {
        let prefs = UserDefaults.standard.persistentDomain(forName: domain)
        guard prefs?[key(.antigravity)] as? Bool == true else { return nil }
        // The old permission only covered the signed CLI.
        guard let value = prefs?[antigravitySourceKey] else { return .cli }
        return (value as? String).flatMap(AntigravitySource.init(rawValue:))
    }

    public static var isDevelopment: Bool { appDomain == "com.aetherix.Glint.dev" }

    public static let claudeSourceKey = "consent.claude.source.v1"

    public static func claudeSource(domain: String = appDomain) -> ClaudeSource? {
        let prefs = UserDefaults.standard.persistentDomain(forName: domain)
        guard prefs?[key(.claude)] as? Bool == true else { return nil }
        // Legacy permission covered the status line only.
        guard let value = prefs?[claudeSourceKey] else { return .cli }
        return (value as? String).flatMap(ClaudeSource.init(rawValue:))
    }

    // Earlier versions enabled everything except explicit opt-outs. That is not consent.
    public static func key(_ service: Assistant) -> String { "consent.v1." + service.rawValue }

    public static func permits(_ service: Assistant, domain: String = appDomain) -> Bool {
        // Only persistently granted consent counts, never launch arguments.
        UserDefaults.standard.persistentDomain(forName: domain)?[key(service)] as? Bool == true
    }

    public static func environment(for service: Assistant) -> [String: String] {
        var values = [
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "LANG": "en_US.UTF-8"
        ]
        if service == .claude {
            values["DISABLE_AUTOUPDATER"] = "1"
            values["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        }
        if service == .antigravity { values["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true" }
        return values
    }

    /// Only signed native tools. Never execute a package manager's script or shim.
    public static func verifiedTool(_ candidate: URL, for service: Assistant) -> URL? {
        var url = candidate.resolvingSymlinksInPath()
        let team: String
        let identifier: String
        switch service {
        case .claude:
            team = "Q6L2SF6YDW"
            identifier = "com.anthropic.claude-code"
        case .codex:
            team = "2DC432GLL2"
            identifier = "codex"
        case .antigravity:
            team = "EQHXZ8M8AV"
            identifier = "cli"
            if url.deletingLastPathComponent().lastPathComponent == ".homebrew-command-wrappers" {
                url = url.deletingLastPathComponent().deletingLastPathComponent()
                    .appendingPathComponent("antigravity").resolvingSymlinksInPath()
            }
        case .grok:
            team = "5Y6N3AJ54S"
            identifier = "agent-host"
        default: return nil
        }
        guard FileManager.default.isExecutableFile(atPath: url.path),
              let values = try? url.resourceValues(forKeys: [.isRegularFileKey]),
              values.isRegularFile == true else { return nil }
        let rule = """
        anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists
        and certificate leaf[subject.OU] = "\(team)"
        """
        var code: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | SecCSFlags.noNetworkAccess.rawValue)
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, [], &info) == errSecSuccess,
              let signedID = (info as? [String: Any])?[kSecCodeInfoIdentifier as String] as? String,
              signedID == identifier || (service == .grok && signedID.hasPrefix("agent-host-")) else { return nil }
        return url
    }
}
