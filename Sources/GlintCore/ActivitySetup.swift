import Foundation

/// Configuration is separate from receiving a live event in the current Glint session.
public enum ActivitySetup: Equatable, Sendable {
    case checking, missing, unreadable, ready, unknown, disabled, unnamed, approval(Int)

    public func label(for service: Assistant, received: Bool, activity: Activity) -> String {
        switch self {
        case .checking: return "Bağlantı kontrol ediliyor…"
        case .missing: return "Glint komutları eksik"
        case .unreadable: return "Bağlantı ayarları okunamadı"
        case .unnamed: return "Codex’te adsız Glint komutları var"
        case .disabled: return "Codex’te Glint komutları kapalı"
        case .approval(let count): return "Codex onayı bekleniyor · \(count) komut"
        case .unknown where !received: return "Kuruldu · Codex onayı doğrulanamadı"
        case .ready, .unknown:
            if received { return activity == .idle ? "Bağlandı" : "Bağlandı · " + activity.rawValue }
            return service == .codex ? "Onaylandı · İlk görev bekleniyor" : "Kuruldu · İlk görev bekleniyor"
        }
    }

    public static func check(_ service: Assistant, request: QuotaRequest, candidates: [URL],
                             approveReviewedCodexHooks: Bool = false) -> Self {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let connection = ProviderConnection.activity(service)
        guard ServicePrivacy.permitsActivity(service), !request.isCancelled,
              let executable = ProviderConnection.hookExecutable else { return .unknown }
        do {
            guard try connection.installed(home: home, executable: executable) else { return .missing }
        } catch { return .unreadable }
        guard service == .codex else { return .ready }
        guard let url = candidates.lazy.compactMap({ ServicePrivacy.verifiedTool($0, for: .codex) }).first,
              ServicePrivacy.permitsActivity(.codex), !request.isCancelled else { return .unknown }
        func call(_ approval: CodexHookApproval? = nil) -> Data? {
            guard !request.isCancelled, ServicePrivacy.permitsActivity(.codex) else { return nil }
            let process = Process()
            process.executableURL = url
            process.arguments = ["app-server"]
            process.currentDirectoryURL = home
            process.environment = ServicePrivacy.environment(for: .codex)
            return request.response(process, service: .codex, timeout: 5, hooks: true, approval: approval)
        }
        guard let data = call(), !request.isCancelled, ServicePrivacy.permitsActivity(.codex) else { return .unknown }
        let state = codexReview(data, home: home, executable: executable)
        guard approveReviewedCodexHooks, case .approval = state,
              let approval = CodexHookApproval(inventory: data, home: home, executable: executable),
              (try? connection.installed(home: home, executable: executable)) == true,
              call(approval) != nil, let verified = call() else { return state }
        return codexReview(verified, home: home, executable: executable)
    }

    // Ignore other tools, other installations of Glint, project overrides and plugin commands.
    static func codexReview(_ data: Data, home: URL, executable: URL) -> Self {
        typealias Object = [String: Any]
        let connection = ProviderConnection.activity(.codex)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? Object,
              let result = root["result"] as? Object, let entries = result["data"] as? [Object],
              entries.count == 1, let entry = entries.first,
              let errors = entry["errors"] as? [Any], errors.isEmpty,
              let hooks = entry["hooks"] as? [Object],
              let events = try? connection.events(for: .codex),
              let command = try? connection.activityCommand(executable: executable) else { return .unknown }
        let sourcePath = home.appendingPathComponent(connection.path).path
        var remaining = Set(events.map { $0.prefix(1).lowercased() + $0.dropFirst() })
        var pending = 0
        var unnamed = false
        for hook in hooks {
            guard hook["source"] as? String == "user", hook["sourcePath"] as? String == sourcePath,
                  hook["handlerType"] as? String == "command",
                  hook["command"] as? String == command,
                  let event = hook["eventName"] as? String, remaining.remove(event) != nil else { continue }
            guard let enabled = hook["enabled"] as? Bool else { return .unknown }
            if !enabled { return .disabled }
            switch hook["trustStatus"] as? String {
            case "trusted": break
            case "untrusted", "modified":
                pending += 1
                if hook["statusMessage"] as? String == nil { unnamed = true }
            default: return .unknown
            }
        }
        if unnamed { return .unnamed }
        if pending > 0 { return .approval(pending) }
        return remaining.isEmpty ? .ready : .unknown
    }
}
