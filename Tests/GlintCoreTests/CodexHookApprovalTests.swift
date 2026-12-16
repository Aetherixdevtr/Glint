import Foundation
import Testing
@testable import GlintCore

struct CodexHookApprovalTests {
    typealias Object = [String: Any]
    private let home = URL(fileURLWithPath: "/Users/Test")
    private let executable = URL(fileURLWithPath: "/Applications/Glint.app/Contents/MacOS/Glint")

    private func records() throws -> [Object] {
        let connection = ProviderConnection.activity(.codex)
        let path = home.appendingPathComponent(connection.path).path
        let command = try connection.activityCommand(executable: executable)
        return try connection.events(for: .codex).map { name in
            let event = name.prefix(1).lowercased() + name.dropFirst()
            let snake = event.map { $0.isUppercase ? "_" + $0.lowercased() : String($0) }.joined()
            return ["command": command, "eventName": event, "source": "user", "sourcePath": path,
                    "handlerType": "command", "statusMessage": "Glint", "timeoutSec": 2,
                    "enabled": true, "isManaged": false, "async": false, "trustStatus": "untrusted",
                    "key": path + ":" + snake + ":1:0", "currentHash": "sha256:" + String(repeating: "a", count: 64)]
        }
    }

    private func approval(_ hooks: [Object]) throws -> CodexHookApproval? {
        let entry: Object = ["hooks": hooks, "errors": []]
        let data = try JSONSerialization.data(withJSONObject: ["result": ["data": [entry]]])
        return CodexHookApproval(inventory: data, home: home, executable: executable)
    }

    @Test func groupOnlyIncludesNewGlintCommands() throws {
        var hooks = try records()
        hooks[0]["trustStatus"] = "trusted"
        var unrelated = hooks[1]
        unrelated["command"] = "/other"
        unrelated["key"] = "other"
        let request = try #require(try approval(hooks + [unrelated]))
        let root = try #require(try JSONSerialization.jsonObject(with: Data(request.message.utf8)) as? Object)
        #expect(root["method"] as? String == "config/batchWrite")
        let params = try #require(root["params"] as? Object)
        let edits = try #require(params["edits"] as? [Object])
        #expect(edits.count == 1)
        #expect(edits[0]["keyPath"] as? String == "hooks.state")
        #expect(edits[0]["mergeStrategy"] as? String == "upsert")
        let values = try #require(edits[0]["value"] as? [String: [String: String]])
        #expect(values.count == 7)
        #expect(values["other"] == nil)
        #expect(values.values.allSatisfy { Array($0.keys) == ["trusted_hash"] })
    }

    @Test func refusesModifiedDisabledAmbiguousOrPartialSets() throws {
        let hooks = try records()
        #expect(try approval(Array(hooks.dropLast())) == nil)
        #expect(try approval(hooks + [hooks[0]]) == nil)
        let changes: Object = ["matcher": "other", "async": true, "enabled": false, "isManaged": true,
            "handlerType": "prompt", "statusMessage": "other", "trustStatus": "modified", "timeoutSec": 4,
            "command": "/tmp/other", "currentHash": "bad", "eventName": "unrelated", "key": "foreign",
            "pluginId": "other", "source": "project", "sourcePath": "/tmp/other"]
        for (field, value) in changes {
            var edited = hooks
            edited[0][field] = value
            #expect(try approval(edited) == nil)
        }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["GLINT_TEST_CODEX"] != nil))
    func signedCodexInDisposableProfile() throws {
        let path = try #require(ProcessInfo.processInfo.environment["GLINT_TEST_CODEX"])
        let tool = try #require(ServicePrivacy.verifiedTool(URL(fileURLWithPath: path), for: .codex))
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let config = folder.appendingPathComponent(".codex")
        let app = folder.appendingPathComponent("Glint.app/Contents/MacOS/Glint")
        try fm.createDirectory(at: config, withIntermediateDirectories: false)
        let other = Data(#"{"hooks":{"Stop":[{"hooks":[{"type":"command","command":"/usr/bin/true"}]}]}}"#.utf8)
        try other.write(to: config.appendingPathComponent("hooks.json"))
        let toml = config.appendingPathComponent("config.toml")
        try Data("[hooks.state.previous]\nenabled = false\n".utf8).write(to: toml)
        try ProviderConnection.activity(.codex).apply(enabled: true, home: folder, executable: app)
        func call(_ approval: CodexHookApproval? = nil) throws -> Data {
            let process = Process()
            process.executableURL = tool
            process.arguments = ["app-server"]
            process.currentDirectoryURL = folder
            process.environment = ["HOME": folder.path, "CODEX_HOME": config.path, "TMPDIR": folder.path,
                                   "PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8"]
            return try #require(QuotaRequest().response(process, service: .codex, timeout: 6, hooks: true, approval: approval))
        }
        let before = try call()
        #expect(ActivitySetup.codexReview(before, home: folder, executable: app) == .approval(8))
        let batch = try #require(CodexHookApproval(inventory: before, home: folder, executable: app))
        _ = try call(batch)
        let after = try call()
        #expect(ActivitySetup.codexReview(after, home: folder, executable: app) == .ready)
        #expect(CodexHookApproval(inventory: after, home: folder, executable: app) == nil)
        let root = try #require(try JSONSerialization.jsonObject(with: after) as? Object)
        let result = try #require(root["result"] as? Object)
        let entries = try #require(result["data"] as? [Object])
        let list = try #require(entries.first?["hooks"] as? [Object])
        #expect(list.first { $0["command"] as? String == "/usr/bin/true" }?["trustStatus"] as? String == "untrusted")
        #expect(try String(contentsOf: toml, encoding: .utf8).contains("enabled = false"))
    }
}
