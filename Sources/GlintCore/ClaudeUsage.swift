import Foundation

/// Status-line consent does not authorize a provider request.
public enum ClaudeUsage {
    static let arguments = [
        "-p", "/usage", "--setting-sources", "", "--strict-mcp-config", "--tools", "",
        "--no-session-persistence", "--output-format", "stream-json", "--verbose",
        "--settings", #"{"disableAllHooks":true}"#
    ]

    static func supported(_ output: Data) -> Bool {
        guard output.count <= 128, let text = String(data: output, encoding: .utf8),
              let match = text.trimmingCharacters(in: .whitespacesAndNewlines)
                .wholeMatch(of: /2\.1\.([0-9]+) \(Claude Code\)/),
              let patch = Int(match.1) else { return false }
        return patch >= 340
    }

    // Retain neither the stream nor its ancillary events. Never interpret prose as quota.
    public static func parse(_ stream: Data, now: Date = Date()) -> Reading? {
        typealias Object = [String: Any]
        guard stream.count <= 1_048_576 else { return nil }
        var periods = [String: Object]()
        var found = false
        for line in stream.split(separator: 10) {
            guard let event = try? JSONSerialization.jsonObject(with: Data(line)) as? Object,
                  event["is_error"] as? Bool != true else { return nil }
            guard let report = event["usage_report"] as? Object else { continue }
            guard !found, let rates = report["rate_limits"] as? Object,
                  let rows = rates["limits"] as? [Object] else { return nil }
            found = true
            for row in rows {
                let id: String
                switch row["kind"] as? String {
                case "session": id = "five_hour"
                case "weekly_all": id = "seven_day"
                default: continue
                }
                guard periods[id] == nil, let percent = row["percent"],
                      let reset = row["resets_at"], reset is String || reset is NSNull else { return nil }
                periods[id] = ["used_percentage": percent, "resets_at": reset]
            }
        }
        guard !periods.isEmpty,
              let data = try? JSONSerialization.data(withJSONObject: ["rate_limits": periods]) else { return nil }
        return LimitParser.parse(data, for: .claude, now: now)
    }
}

extension QuotaRequest {
    public func readClaudeUsage(candidates: [URL]) -> Reading? {
        func allowed() -> Bool { !isCancelled && ServicePrivacy.claudeSource() == .usage }
        guard allowed(), let tool = candidates.lazy.compactMap({ ServicePrivacy.verifiedTool($0, for: .claude) }).first else { return nil }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        defer { try? fm.removeItem(at: work) }
        func execute(_ args: [String], timeout: TimeInterval) -> Data? {
            guard allowed() else { return nil }
            let process = Process()
            process.executableURL = tool
            process.currentDirectoryURL = work
            process.environment = ServicePrivacy.environment(for: .claude)
            process.arguments = args
            return response(process, service: .claude, timeout: timeout)
        }
        guard let version = execute(["--version"], timeout: 5), ClaudeUsage.supported(version),
              allowed() else { return nil }
        guard let data = execute(ClaudeUsage.arguments, timeout: 20), allowed() else {
            if ServicePrivacy.isDevelopment { print("Claude usage request failed or cancelled") }
            return nil
        }
        if ServicePrivacy.isDevelopment {
            print("Claude usage report present", data.range(of: Data(#""usage_report""#.utf8)) != nil)
        }
        return ClaudeUsage.parse(data)
    }
}
