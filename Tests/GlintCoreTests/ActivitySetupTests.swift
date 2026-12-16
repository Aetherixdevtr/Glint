import Foundation
import Testing
@testable import GlintCore

struct ActivitySetupTests {
    private let executable = URL(fileURLWithPath: "/Applications/Mac's Apps/Glint.app/Contents/MacOS/Glint")
    private let home = URL(fileURLWithPath: "/Users/Test")

    @Test(arguments: [Assistant.claude, .codex, .cursor, .antigravity])
    func checkOnlyInspectsTheExactInstallation(_ service: Assistant) throws {
        let folder = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let connection = ProviderConnection.activity(service)
        let file = folder.appendingPathComponent(connection.path)
        #expect(try !connection.installed(home: folder, executable: executable))
        #expect(try fm.contentsOfDirectory(atPath: folder.path).isEmpty)
        try connection.apply(enabled: true, home: folder, executable: executable)
        let original = try Data(contentsOf: file)
        #expect(try connection.installed(home: folder, executable: executable))
        let other = URL(fileURLWithPath: "/tmp/Glint")
        #expect((try? connection.installed(home: folder, executable: other)) != true)
        #expect(try Data(contentsOf: file) == original)
        try Data("{".utf8).write(to: file)
        #expect(throws: ProviderConnection.Failure.unknownFormat) {
            try connection.installed(home: folder, executable: executable)
        }
        #expect(try Data(contentsOf: file) == Data("{".utf8))
    }

    @Test func reviewIsScopedToOurCommandsAndEveryEvent() throws {
        let connection = ProviderConnection.activity(.codex)
        let events = try connection.events(for: .codex)
        let command = try ProviderConnection.quoted(executable) + " --glint-activity Codex"
        let hooks: [[String: Any]] = events.map {
            ["handlerType": "command", "command": command, "eventName": $0.prefix(1).lowercased() + $0.dropFirst(),
             "source": "user", "sourcePath": home.appendingPathComponent(connection.path).path,
             "trustStatus": "trusted", "enabled": true, "statusMessage": "Glint"]
        }
        func check(_ hooks: [[String: Any]]) throws -> ActivitySetup {
            let entry: [String: Any] = ["hooks": hooks, "errors": []]
            let data = try JSONSerialization.data(withJSONObject: ["result": ["data": [entry]]])
            return ActivitySetup.codexReview(data, home: home, executable: executable)
        }
        #expect(try check(hooks) == .ready)
        var partial = hooks
        partial[0]["trustStatus"] = "untrusted"
        partial[1]["trustStatus"] = "modified"
        #expect(try check(partial) == .approval(2))
        var legacy = partial
        legacy[0]["statusMessage"] = nil
        #expect(try check(legacy) == .unnamed)
        legacy[0]["trustStatus"] = "trusted"
        #expect(try check(legacy) == .approval(1))
        partial[2]["enabled"] = false
        #expect(try check(partial) == .disabled)
        for field in ["command", "source", "sourcePath", "handlerType", "eventName", "trustStatus"] {
            var changed = hooks
            changed[0][field] = "other"
            #expect(try check(changed) == .unknown)
        }
        var unrelated = partial[0]
        unrelated["command"] = command + " --other"
        #expect(try check([unrelated] + hooks) == .ready)
        #expect(try check([]) == .unknown)
        #expect(ActivitySetup.codexReview(Data(), home: home, executable: executable) == .unknown)
    }

    @Test func installedIsNotEvidenceOfLiveDelivery() {
        for service in Assistant.allCases where ActivityBridge.supports(service) {
            #expect(!ActivitySetup.ready.label(for: service, received: false, activity: .idle).contains("Bağlandı"))
            #expect(ActivitySetup.ready.label(for: service, received: true, activity: .idle) == "Bağlandı")
            #expect(ActivitySetup.ready.label(for: service, received: true, activity: .working).contains("Çalışıyor"))
            for setup in [ActivitySetup.approval(3), .disabled, .missing, .unreadable] {
                #expect(!setup.label(for: service, received: true, activity: .idle).contains("Bağlandı"))
            }
        }
    }

    @Test func checkAsksOnlyForHookMetadata() throws {
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/bin/sh")
        server.arguments = ["-c", #"""
        read -r init
        case "$init" in *'"experimentalApi":true'*) ;; *) exit 1 ;; esac
        echo '{"id":1,"result":{}}'
        read -r ready
        read -r query
        case "$query" in *'"method":"hooks/list"'*) echo '{"id":2,"result":{"data":[]}}' ;; *) exit 1 ;; esac
        """#]
        let response = try #require(QuotaRequest().response(server, service: .codex, timeout: 2, hooks: true))
        #expect(String(decoding: response, as: UTF8.self) == #"{"id":2,"result":{"data":[]}}"#)
    }
}
