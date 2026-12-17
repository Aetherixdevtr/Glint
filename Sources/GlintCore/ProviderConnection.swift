import Foundation
import Darwin

/// Explicitly requested edits to user-level hooks. No project files or credential stores.
public enum ProviderConnection: Equatable, Sendable {
    case activity(Assistant)
    case claudeStatus

    public enum Failure: Error {
        case unsafeFile, unknownFormat, occupied, changed, unsupported
    }

    public var path: String {
        switch self {
        case .activity(.codex): ".codex/hooks.json"
        case .activity(.claude), .claudeStatus: ".claude/settings.json"
        case .activity(.cursor): ".cursor/hooks.json"
        case .activity(.antigravity): ".gemini/config/hooks.json"
        default: ""
        }
    }

    /// Homebrew changes Cellar directories on upgrade. Only use the opt link
    /// when it resolves to the running installation.
    public static var hookExecutable: URL? {
        guard let executable = Bundle.main.executableURL,
              Bundle.main.infoDictionary?["GlintInstallChannel"] as? String == "homebrew" else {
            return Bundle.main.executableURL
        }
        let actual = executable.resolvingSymlinksInPath()
        for prefix in ["/opt/homebrew", "/usr/local"] {
            let stable = URL(fileURLWithPath: prefix + "/opt/glint/Glint.app/Contents/MacOS/Glint")
            if actual.path.hasPrefix(prefix + "/Cellar/glint/"),
               stable.resolvingSymlinksInPath() == actual { return stable }
        }
        return nil
    }

    public func apply(enabled: Bool) throws {
        guard let executable = ProviderConnection.hookExecutable else { throw Failure.unsupported }
        try apply(enabled: enabled, home: FileManager.default.homeDirectoryForCurrentUser, executable: executable)
    }

    private typealias Object = [String: Any]

    func events(for service: Assistant) throws -> [String] {
        let common = ["UserPromptSubmit", "PermissionRequest", "PostToolUse", "Stop", "Interrupt",
                      "SessionEnd", "SubagentStart", "SubagentStop"]
        switch service {
        case .codex: return common
        case .claude: return common + ["StopFailure"]
        case .cursor: return ["beforeSubmitPrompt", "stop", "sessionEnd"]
        case .antigravity: return ["PreInvocation", "Stop"]
        default: throw Failure.unsupported
        }
    }

    static func quoted(_ executable: URL) throws -> String {
        guard executable.isFileURL, executable.path.hasPrefix("/"),
              executable.path.rangeOfCharacter(from: .controlCharacters) == nil else { throw Failure.unsupported }
        return "'" + executable.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public func activityCommand(executable: URL? = ProviderConnection.hookExecutable) throws -> String {
        guard case .activity(let service) = self, ActivityBridge.supports(service),
              let executable else { throw Failure.unsupported }
        return try Self.quoted(executable) + " --glint-activity " + service.rawValue
    }

    func edit(_ data: Data?, enabled: Bool, executable: URL, preserveLegacyNames: Bool = false) throws -> Data? {
        guard !path.isEmpty else { throw Failure.unsupported }
        var root: Object = [:]
        if let data {
            guard let json = try? JSONSerialization.jsonObject(with: data) as? Object else { throw Failure.unknownFormat }
            root = json
        }
        let original = root as NSDictionary
        switch self {
        case .claudeStatus:
            let status = ["type": "command", "command": try Self.quoted(executable) + " --claude-status"]
            if let current = root["statusLine"] {
                guard (current as? [String: String]) == status else { throw Failure.occupied }
            }
            root["statusLine"] = enabled ? status : nil
        case .activity(let service):
            let container = service == .antigravity ? "glint-activity" : "hooks"
            if service == .cursor {
                if let version = root["version"] {
                    guard version as? Int == 1 else { throw Failure.unknownFormat }
                } else if enabled { root["version"] = 1 }
            }
            guard var handlers = (root[container] ?? Object()) as? Object else { throw Failure.unknownFormat }
            let command = try activityCommand(executable: executable)
            let action: Object = ["type": "command", "command": command, "timeout": 2]
            let legacy: Object = ["hooks": [action]]
            let item: Object
            switch service {
            case .codex:
                var named = action
                named["statusMessage"] = "Glint"
                item = ["hooks": [named]]
            case .cursor: item = ["command": command, "timeout": 2]
            case .antigravity: item = action
            default: item = legacy
            }
            if service == .antigravity, !handlers.isEmpty {
                // This entire named hook belongs to Glint or to somebody else. Never mix them.
                let expected = Dictionary(uniqueKeysWithValues: try events(for: service).map { ($0, [item]) })
                guard (handlers as NSDictionary).isEqual(to: expected) else { throw Failure.occupied }
            }
            for name in try events(for: service) {
                guard var entries = (handlers[name] ?? [Object]()) as? [Object] else { throw Failure.unknownFormat }
                let matches: (Object) -> Bool = {
                    ($0 as NSDictionary).isEqual(to: item) ||
                        (service == .codex && ($0 as NSDictionary).isEqual(to: legacy))
                }
                if enabled {
                    if let index = entries.firstIndex(where: matches) {
                        // Update in place so the order of other handlers stays intact.
                        if !preserveLegacyNames { entries[index] = item }
                    } else { entries.append(item) }
                } else {
                    entries.removeAll(where: matches)
                }
                if !entries.isEmpty { handlers[name] = entries }
                else if handlers[name] != nil, (handlers[name] as? [Object])?.isEmpty == false { handlers[name] = nil }
            }
            if !handlers.isEmpty { root[container] = handlers }
            else if let old = root[container] as? Object, !old.isEmpty { root[container] = nil }
        }
        if original.isEqual(to: root) { return data }
        var result = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        result.append(10)
        return result
    }

    // Checking an existing connection must never create a directory or rewrite a file.
    func installed(home: URL, executable: URL) throws -> Bool {
        let url = home.appendingPathComponent(path)
        guard !path.isEmpty, let current = try snapshot(url) else { return false }
        return try edit(current, enabled: true, executable: executable, preserveLegacyNames: true) == current
    }

    func apply(enabled: Bool, home: URL, executable: URL) throws {
        guard !path.isEmpty else { throw Failure.unsupported }
        let url = home.appendingPathComponent(path)
        let parent = url.deletingLastPathComponent()
        let manager = FileManager.default
        var dir = home
        for component in path.split(separator: "/").dropLast() {
            dir.appendPathComponent(String(component), isDirectory: true)
            var info = stat()
            if lstat(dir.path, &info) != 0 {
                guard errno == ENOENT else { throw Failure.unsafeFile }
                if !enabled { return }
                guard mkdir(dir.path, 0o700) == 0, lstat(dir.path, &info) == 0 else { throw Failure.unsafeFile }
            }
            guard info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFDIR,
                  info.st_mode & 0o022 == 0 else { throw Failure.unsafeFile }
        }

        let original = try snapshot(url)
        guard let output = try edit(original, enabled: enabled, executable: executable), output != original else { return }
        let temporary = parent.appendingPathComponent(".glint-" + UUID().uuidString)
        let fd = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW_ANY | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw Failure.unsafeFile }
        defer { close(fd); try? manager.removeItem(at: temporary) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        try handle.write(contentsOf: output)
        try handle.synchronize()
        guard try snapshot(url) == original else { throw Failure.changed }
        if original == nil {
            guard renamex_np(temporary.path, url.path, UInt32(RENAME_EXCL)) == 0 else { throw Failure.changed }
        } else {
            guard rename(temporary.path, url.path) == 0 else { throw Failure.changed }
        }
    }

    private func snapshot(_ url: URL) throws -> Data? {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW_ANY | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else {
            if errno == ENOENT { return nil }
            throw Failure.unsafeFile
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
              info.st_nlink == 1, info.st_mode & 0o022 == 0, info.st_size <= 1_048_576 else {
            throw Failure.unsafeFile
        }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let bytes = try handle.read(upToCount: Int(info.st_size) + 1),
              bytes.count == info.st_size else { throw Failure.changed }
        return bytes
    }
}
