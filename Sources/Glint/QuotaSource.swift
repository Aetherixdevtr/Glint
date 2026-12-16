import Foundation
import GlintCore

enum QuotaSource {
    static func readGrok(_ request: QuotaRequest) -> GrokSample? {
        guard let mode = ServicePrivacy.grokSource() else { return nil }
        let cancelled = { request.isCancelled || ServicePrivacy.grokSource() != mode }
        return mode.resolve(agent: { read(.grok, request: request) },
                            desktop: { GrokDesktopCache.read(cancelled: cancelled) },
                            cancelled: cancelled)
    }

    static func readAntigravity(_ request: QuotaRequest) async -> (Reading, AntigravitySource)? {
        guard let mode = ServicePrivacy.antigravitySource() else { return nil }
        let result = await mode.firstAvailable { source in
            guard !request.isCancelled, !Task.isCancelled, ServicePrivacy.antigravitySource() == mode else { return nil }
            switch source {
            case .desktop: return await AntigravityDesktop.read()
            case .cli: return read(.antigravity, request: request)
            case .automatic: return nil
            }
        }
        return ServicePrivacy.antigravitySource() == mode ? result : nil
    }

    static func candidates(_ service: Assistant, desktop: URL? = nil) -> [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let bins = [home.path + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", home.path + "/.bun/bin"]
        func tools(_ name: String) -> [URL] {
            bins.map { URL(fileURLWithPath: $0).appendingPathComponent(name) }
        }
        var urls: [URL]
        switch service {
        case .codex:
            urls = tools("codex")
            // Use the signed native helper bundled with ChatGPT even without a separate CLI install.
            for app in [desktop, URL(fileURLWithPath: "/Applications/ChatGPT.app"),
                        URL(fileURLWithPath: "/Applications/Codex.app")].compactMap({ $0 }) {
                urls.append(app.appendingPathComponent("Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"))
                urls.append(app.appendingPathComponent("Contents/Resources/codex"))
            }
        case .grok:
            urls = tools("grok") + tools("cursor-agent") + [home.appendingPathComponent(".grok/bin/agent-host")]
        case .antigravity: urls = tools("agy")
        case .claude: urls = tools("claude")
        case .cursor, .chatGPT: return []
        }
        var seen = Set<URL>()
        return urls.filter { FileManager.default.isExecutableFile(atPath: $0.path)
            && seen.insert($0.resolvingSymlinksInPath()).inserted }
    }

    // Run off the main thread. A short-lived app-server handles one read per refresh.
    static func read(_ service: Assistant, request: QuotaRequest, desktop: URL? = nil) -> Reading? {
        request.read(service, candidates: candidates(service, desktop: desktop))
    }
}
