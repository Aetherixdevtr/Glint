import Darwin
import Foundation
import Security

/// One read-only call to the local hub published by the signed Antigravity runtime.
/// No browser login, account tokens, process arguments or port discovery.
public enum AntigravityDesktop {
    public static func read() async -> Reading? {
        guard ServicePrivacy.antigravitySource()?.order.contains(.desktop) == true,
              let data = await query(), !Task.isCancelled,
              ServicePrivacy.antigravitySource()?.order.contains(.desktop) == true else { return nil }
        return LimitParser.parse(data, for: .antigravity)
    }

    struct Hub: Decodable {
        let pid: Int32
        let httpPort: Int
        fileprivate let csrfToken: String

        var valid: Bool {
            pid > 1 && (1024...65535).contains(httpPort) && (1...256).contains(csrfToken.utf8.count)
                && csrfToken.utf8.allSatisfy { $0 > 32 && $0 < 127 }
        }
    }

    static func registration(in folder: URL) -> Hub? {
        guard folder.resolvingSymlinksInPath().path == folder.path else { return nil }
        let dir = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        var info = stat()
        guard fstat(dir, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        let registrations = names.filter {
            $0.hasPrefix("hub_") && $0.hasSuffix(".json") && (10...29).contains($0.utf8.count)
                && $0.dropFirst(4).dropLast(5).allSatisfy(\.isNumber)
        }
        guard registrations.count == 1, let name = registrations.first else { return nil }
        let fd = openat(dir, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o077 == 0,
              info.st_mode & S_IFMT == S_IFREG, info.st_nlink == 1, (1...4096).contains(info.st_size) else { return nil }
        var data = Data(count: Int(info.st_size))
        let count = data.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        guard count == info.st_size, let hub = try? JSONDecoder().decode(Hub.self, from: data),
              hub.valid else { return nil }
        return hub
    }

    private static func verifiedPeer(_ hub: Hub) -> Bool {
        let attributes = [kSecGuestAttributePid as String: NSNumber(value: hub.pid)] as CFDictionary
        var code: SecCode?
        var requirement: SecRequirement?
        let rule = """
        anchor apple generic and identifier "language_server"
        and certificate leaf[subject.OU] = "EQHXZ8M8AV"
        """
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement,
              SecCodeCheckValidity(code, [], requirement) == errSecSuccess else { return false }

        // Check ownership of the single advertised loopback listener. Never try other ports.
        let check = Process()
        check.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        check.arguments = ["-nP", "-a", "-p", String(hub.pid), "-iTCP@127.0.0.1:\(hub.httpPort)", "-sTCP:LISTEN", "-t"]
        check.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        check.standardInput = FileHandle.nullDevice
        check.standardOutput = FileHandle.nullDevice
        check.standardError = FileHandle.nullDevice
        do { try check.run() } catch { return false }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) { [weak check] in
            if let check, check.isRunning { check.terminate() }
        }
        check.waitUntilExit()
        return check.terminationReason == .exit && check.terminationStatus == 0 &&
            SecCodeCheckValidity(code, [], requirement) == errSecSuccess
    }

    private final class LocalOnly: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static func query() async -> Data? {
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity/daemon")
        guard !Task.isCancelled, let hub = registration(in: folder), verifiedPeer(hub), !Task.isCancelled,
              let url = URL(string: "http://127.0.0.1:\(hub.httpPort)/exa.language_server_pb.LanguageServerService/RetrieveUserQuotaSummary")
        else { return nil }
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 5
        let session = URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue(hub.csrfToken, forHTTPHeaderField: "X-Codeium-Csrf-Token")
        request.httpBody = Data(#"{"metadata":{"ideName":"antigravity","locale":"en"}}"#.utf8)
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, response.url == url,
                  response.expectedContentLength <= 262144 else { return nil }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 262144, !Task.isCancelled else { return nil }
                data.append(byte)
            }
            return data
        } catch { return nil }
    }
}
