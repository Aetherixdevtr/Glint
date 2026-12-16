import AppKit
import GlintCore

// Hook invocations must never create an NSApplication or run a diagnostic.
if CommandLine.arguments.dropFirst().first == "--glint-activity" {
    if CommandLine.arguments.count == 3, let service = Assistant(rawValue: CommandLine.arguments[2]) {
        ActivityBridge.forward(service: service)
    }
    print("{}")
    exit(0)
}

// Report setup only. Never print command lines, payloads, account or project identifiers.
if CommandLine.arguments.contains("--check-tasks") {
    for service in Assistant.allCases where ActivityBridge.supports(service) && ServicePrivacy.permitsActivity(service) {
        let tools = service == .codex ? QuotaSource.candidates(service) : []
        print(service.rawValue, ActivitySetup.check(service, request: QuotaRequest(), candidates: tools))
    }
    exit(0)
}

if CommandLine.arguments.contains("--check-claude-desktop") {
    guard ServicePrivacy.claudeSource()?.includesDesktop == true else { print("Desktop disabled"); exit(1) }
    let snapshot = ClaudeDesktopCache.read(cancelled: { false })
    print("Claude Desktop", snapshot == nil ? "no matching entry" : "entry found",
          snapshot?.reading?.current(at: Date()).count ?? 0, "windows")
    exit(0)
}

let checkAll = CommandLine.arguments.contains("--check-limits")
let checkGrok = CommandLine.arguments.contains("--check-grok")
let checkAntigravity = CommandLine.arguments.contains("--check-antigravity")
if checkAll || checkGrok || checkAntigravity {
    Task.detached {
        if checkAll && ServicePrivacy.permits(.codex) {
            let reading = QuotaSource.read(.codex, request: QuotaRequest())
            print(Assistant.codex.groupName, reading?.current(at: Date()).count ?? 0, "windows")
        }
        if (checkAll || checkGrok), let mode = ServicePrivacy.grokSource() {
            let result = QuotaSource.readGrok(QuotaRequest())
            let source: String
            switch result {
            case .agentHost: source = "agent-host"
            case .desktop: source = "Desktop"
            case .ambiguous, nil: source = "unavailable"
            }
            print("Grok", mode.rawValue, source, result?.reading?.current(at: Date()).count ?? 0, "current windows")
            if checkGrok && mode == .automatic {
                let fallback = GrokDesktopCache.read(cancelled: { false })
                print("Grok Desktop", fallback?.reading?.lastKnown(at: Date()).count ?? 0, "saved windows")
            }
        }
        if (checkAll || checkAntigravity), ServicePrivacy.permits(.antigravity) {
            let result = await QuotaSource.readAntigravity(QuotaRequest())
            print("Antigravity", result?.1.rawValue ?? "unavailable", result?.0.current(at: Date()).count ?? 0, "windows")
        }
        exit(0)
    }
    dispatchMain()
}

if CommandLine.arguments.contains("--claude-status") {
    ClaudeBridge.forwardStatus()
    exit(0)
}

let app = NSApplication.shared
if CommandLine.arguments.contains("--test-notification") || CommandLine.arguments.contains("--check-notifications") {
    app.setActivationPolicy(.accessory)
    Task { @MainActor in
        print("Notifications", await GlintNotifications.access().rawValue)
        if CommandLine.arguments.contains("--test-notification") {
            let result = await GlintNotifications.sendTest()
            print("Test", result.rawValue, "access", await GlintNotifications.access().rawValue)
            exit(result == .blocked || result == .failed ? 1 : 0)
        }
        exit(0)
    }
    app.run()
    exit(0)
}
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
