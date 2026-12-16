import Foundation
import Darwin

/// One request per refresh. A failed attempt can still fall back to a local cache.
public final class QuotaRequest: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var running: Process?

    public init() {}
    public var isCancelled: Bool { lock.withLock { cancelled } }

    public func cancel() {
        let process = lock.withLock {
            cancelled = true
            let child = running
            running = nil
            return child
        }
        if let process { stop(process) }
    }

    private func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        // Only signal the exact child started by this request, never its process group.
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.5) {
            if process.isRunning { _ = kill(process.processIdentifier, SIGKILL) }
        }
    }

    public func read(_ service: Assistant, candidates: [URL]) -> Reading? {
        guard [.codex, .grok, .antigravity].contains(service),
              !isCancelled, ServicePrivacy.permits(service),
              let url = candidates.lazy.compactMap({ ServicePrivacy.verifiedTool($0, for: service) }).first,
              ServicePrivacy.permits(service), !isCancelled else { return nil }
        if service == .grok {
            guard let mode = ServicePrivacy.grokSource(), mode != .desktop else { return nil }
        }
        if service == .antigravity, ServicePrivacy.antigravitySource()?.order.contains(.cli) != true { return nil }
        let process = Process()
        process.executableURL = url
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.arguments = service == .codex ? ["app-server"] : ["usage", "--json"]
        process.environment = ServicePrivacy.environment(for: service)
        return run(process, service: service, timeout: 18)
    }

    func run(_ process: Process, service: Assistant, timeout: TimeInterval) -> Reading? {
        guard let data = response(process, service: service, timeout: timeout) else { return nil }
        return LimitParser.parse(data, for: service)
    }

    // Reuse the bounded process, I/O and cancellation path for one app-server operation.
    func response(_ process: Process, service: Assistant, timeout: TimeInterval, hooks: Bool = false, approval: CodexHookApproval? = nil) -> Data? {
        let output = Pipe(), input = Pipe()
        let completed = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in completed.signal() }
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = input
        let deadline = DispatchTime.now() + timeout
        let out = output.fileHandleForReading, writer = input.fileHandleForWriting
        do {
            guard try lock.withLock({
                guard !cancelled, running == nil else { return false }
                try process.run()
                running = process
                return true
            }) else { return nil }
            defer {
                try? writer.close()
                try? out.close()
                let ownsProcess = lock.withLock {
                    guard running === process else { return false }
                    running = nil
                    return true
                }
                if ownsProcess { stop(process) }
            }
            let fd = out.fileDescriptor
            guard fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else { return nil }
            if service == .codex {
                guard fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1) == 0,
                      fcntl(writer.fileDescriptor, F_SETFL, O_NONBLOCK) == 0 else { return nil }
                let initialize = hooks
                    ? #"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"glint","title":"Glint","version":"0.1.0"},"capabilities":{"experimentalApi":true}}}"#
                    : #"{"method":"initialize","id":1,"params":{"clientInfo":{"name":"glint","title":"Glint","version":"0.1.0"}}}"#
                try writer.write(contentsOf: Data((initialize + "\n").utf8))
            } else {
                try writer.close()
            }
            var sentRead = false
            var buffer = Data(), total = 0
            var bytes = [UInt8](repeating: 0, count: 16_384)
            var watch = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            while !isCancelled && DispatchTime.now() < deadline {
                let now = DispatchTime.now().uptimeNanoseconds
                guard deadline.uptimeNanoseconds > now else { return nil }
                let delay = min(250, Int((deadline.uptimeNanoseconds - now) / 1_000_000) + 1)
                let result = poll(&watch, 1, Int32(delay))
                if result == 0 || (result < 0 && errno == EINTR) { continue }
                guard result > 0, !isCancelled, DispatchTime.now() < deadline else { return nil }
                let count = Darwin.read(fd, &bytes, bytes.count)
                if count < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                guard count >= 0 else { return nil }
                if count == 0 {
                    guard service != .codex else { return nil }
                    while !isCancelled && DispatchTime.now() < deadline {
                        if completed.wait(timeout: min(deadline, .now() + .milliseconds(100))) == .success {
                            guard !isCancelled, DispatchTime.now() < deadline, process.terminationStatus == 0 else { return nil }
                            return buffer
                        }
                    }
                    return nil
                }
                total += count
                guard total <= 1_048_576 else { return nil }
                buffer.append(contentsOf: bytes.prefix(count))
                guard service == .codex else { continue }
                while let end = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[..<end])
                    buffer.removeSubrange(...end)
                    guard let row = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                          let id = row["id"] as? Int else { continue }
                    if id == 2, sentRead, !isCancelled, DispatchTime.now() < deadline {
                        return line
                    }
                    if id == 1 && !sentRead {
                        let ready = #"{"method":"initialized","params":{}}"#
                        let query = approval?.message ?? (hooks
                            ? #"{"method":"hooks/list","id":2,"params":{"cwds":[]}}"#
                            : #"{"method":"account/rateLimits/read","id":2}"#)
                        try writer.write(contentsOf: Data((ready + "\n" + query + "\n").utf8))
                        sentRead = true
                    }
                }
            }
        } catch { return nil }
        return nil
    }
}
