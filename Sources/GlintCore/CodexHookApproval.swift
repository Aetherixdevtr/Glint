import Foundation

/// One explicit review of the eight fixed commands shown in the connection sheet.
/// Only Codex supplies the keys and hashes. Never change its enabled flags or global policy.
struct CodexHookApproval {
    let message: String

    init?(inventory: Data, home: URL, executable: URL) {
        typealias Object = [String: Any]
        let connection = ProviderConnection.activity(.codex)
        let path = home.appendingPathComponent(connection.path).path
        guard let command = try? connection.activityCommand(executable: executable),
              let events = try? connection.events(for: .codex),
              let root = try? JSONSerialization.jsonObject(with: inventory) as? Object,
              let result = root["result"] as? Object, let entries = result["data"] as? [Object],
              entries.count == 1, let entry = entries.first,
              (entry["errors"] as? [Any])?.isEmpty == true,
              let hooks = entry["hooks"] as? [Object] else { return nil }
        var remaining = Set(events.map { $0.prefix(1).lowercased() + $0.dropFirst() })
        var updates: [String: [String: String]] = [:]
        for hook in hooks {
            guard hook["source"] as? String == "user", hook["sourcePath"] as? String == path,
                  hook["command"] as? String == command else { continue }
            guard let event = hook["eventName"] as? String, remaining.remove(event) != nil,
                  hook["enabled"] as? Bool == true, hook["isManaged"] as? Bool == false,
                  hook["handlerType"] as? String == "command", hook["statusMessage"] as? String == "Glint",
                  hook["timeoutSec"] as? Int == 2, hook["async"] as? Bool == false,
                  ["matcher", "additionalContextLimit", "pluginId", "environmentId"].allSatisfy({
                      hook[$0] == nil || hook[$0] is NSNull
                  }) else { return nil }
            if hook["trustStatus"] as? String == "trusted" { continue }
            let snake = event.map { $0.isUppercase ? "_" + $0.lowercased() : String($0) }.joined()
            let prefix = path + ":" + snake + ":"
            guard hook["trustStatus"] as? String == "untrusted",
                  let key = hook["key"] as? String, key.hasPrefix(prefix), key.hasSuffix(":0"),
                  let index = UInt(key.dropFirst(prefix.count).dropLast(2)), key == prefix + String(index) + ":0",
                  let hash = hook["currentHash"] as? String, hash.hasPrefix("sha256:"),
                  hash.utf8.count == 71, hash.dropFirst(7).allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
            updates[key] = ["trusted_hash": hash]
        }
        guard remaining.isEmpty, !updates.isEmpty else { return nil }
        let edit: Object = ["keyPath": "hooks.state", "mergeStrategy": "upsert", "value": updates]
        let params: Object = ["edits": [edit], "reloadUserConfig": true]
        let rpc: Object = ["method": "config/batchWrite", "id": 2, "params": params]
        guard let data = try? JSONSerialization.data(withJSONObject: rpc) else { return nil }
        message = String(decoding: data, as: UTF8.self)
    }
}
