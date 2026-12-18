import CryptoKit
import Darwin
import Dispatch
import Foundation

public struct ActivityEvent: Equatable, Sendable {
    enum Kind: UInt8, Sendable {
        case started = 1, waiting, resumed, done, failed, cancelled, sessionEnded, sessionDone, sessionFailed
    }

    static let digestSize = 32

    public let service: Assistant
    let kind: Kind
    let session: Data
    let task: Data?
    let isAgent: Bool

    fileprivate var frame: [UInt8] {
        let taskType: UInt8 = isAgent ? 2 : (task == nil ? 0 : 1)
        return [kind.rawValue, taskType] + session
            + (task ?? Data(repeating: 0, count: Self.digestSize))
    }

    fileprivate init?(service: Assistant, frame: [UInt8]) {
        guard frame.count == 2 + 2 * Self.digestSize,
              let kind = Kind(rawValue: frame[0]),
              frame[1] <= 2 else { return nil }
        let sessionEnd = kind == .sessionEnded || kind == .sessionDone || kind == .sessionFailed
        guard !sessionEnd || frame[1] == 0 else { return nil }
        self.init(
            service: service, kind: kind,
            session: Data(frame[2..<(2 + Self.digestSize)]),
            task: frame[1] == 0 ? nil : Data(frame.suffix(Self.digestSize)), isAgent: frame[1] == 2
        )
    }

    init(service: Assistant, kind: Kind, session: Data, task: Data?, isAgent: Bool = false) {
        self.service = service
        self.kind = kind
        self.session = session
        self.task = task
        self.isAgent = isAgent
    }

    // The provider payload stays in the short-lived helper. The wire format has no text fields.
    static func decode(_ data: Data, for service: Assistant, using key: SymmetricKey) -> Self? {
        guard data.count <= ActivityBridge.maximumInputSize,
              let payload = try? JSONDecoder().decode(HookPayload.self, from: data),
              let (kind, session, task) = payload.activity(for: service),
              let session = digest(session, namespace: "session", using: key) else { return nil }
        if let task {
            guard let hash = digest(task.id, namespace: task.namespace, using: key) else { return nil }
            return Self(service: service, kind: kind, session: session, task: hash, isAgent: task.namespace == "agent")
        }
        return Self(service: service, kind: kind, session: session, task: nil)
    }

    private static func digest(_ identifier: String, namespace: String, using key: SymmetricKey) -> Data? {
        let bytes = identifier.utf8
        guard (1...192).contains(bytes.count), bytes.allSatisfy({
            switch $0 {
            case 45, 46, 48...57, 58, 65...90, 95, 97...122: true
            default: false
            }
        }) else { return nil }
        return Data(HMAC<SHA256>.authenticationCode(for: Data((namespace + "\0" + identifier).utf8), using: key))
    }
}

private struct HookPayload: Decodable {
    let hook_event_name: String?
    let session_id: String?
    let prompt_id: String?
    let turn_id: String?
    let agent_id: String?
    let conversation_id: String?
    let generation_id: String?
    let status: String?
    let reason: String?
    let hookEventName: String?
    let conversationId: String?
    let fullyIdle: Bool?
    let terminationReason: String?

    typealias Task = (namespace: String, id: String)

    func activity(for service: Assistant) -> (ActivityEvent.Kind, String, Task?)? {
        switch service {
        case .claude, .codex:
            guard let session = session_id else { return nil }
            let turn = service == .claude ? prompt_id : turn_id
            let task: Task? = turn.map { ("turn", $0) }
            let agent: Task? = agent_id.map { ("agent", $0) }
            let current = service == .claude ? agent ?? task : task
            switch hook_event_name {
            case "UserPromptSubmit": return (.started, session, current)
            case "PermissionRequest": return (.waiting, session, current)
            case "PostToolUse": return (.resumed, session, current)
            case "Stop": return (.done, session, current)
            case "StopFailure" where service == .claude: return (.failed, session, current)
            case "Interrupt": return (.cancelled, session, current)
            case "SessionEnd": return (.sessionEnded, session, nil)
            case "SubagentStart":
                guard let agent else { return nil }
                return (.started, session, agent)
            case "SubagentStop":
                guard let agent else { return nil }
                return (.done, session, agent)
            default: return nil
            }
        case .cursor:
            guard let session = conversation_id ?? session_id else { return nil }
            if hook_event_name == "sessionEnd" {
                switch reason {
                case "completed": return (.sessionDone, session, nil)
                case "error": return (.sessionFailed, session, nil)
                case "aborted", "window_close", "user_close", nil: return (.sessionEnded, session, nil)
                default: return nil
                }
            }
            let task: Task? = generation_id.map { ("turn", $0) }
            switch hook_event_name {
            case "beforeSubmitPrompt": return (.started, session, task)
            case "stop":
                switch status {
                case "completed": return (.done, session, task)
                case "error": return (.failed, session, task)
                case "aborted": return (.cancelled, session, task)
                default: return nil
                }
            default: return nil
            }
        case .antigravity:
            guard let session = conversationId else { return nil }
            switch hookEventName {
            case "PreInvocation": return (.started, session, nil)
            case "Stop":
                if fullyIdle == false { return (.started, session, nil) }
                switch terminationReason {
                case "ERROR", "MAX_INVOCATIONS", "MAX_FORCED_INVOCATIONS", "MAX_TOKEN_BUDGET_EXCEEDED":
                    return (.failed, session, nil)
                case "USER_CANCELED": return (.cancelled, session, nil)
                case "NO_TOOL_CALL", "TERMINAL_STEP_TYPE", "TERMINAL_CUSTOM_HOOK", "INJECTED_RESPONSE":
                    return (.done, session, nil)
                default: return nil
                }
            default: return nil
            }
        case .chatGPT, .grok:
            return nil
        }
    }
}

public enum ActivityBridge {
    fileprivate static let services: [Assistant] = [.claude, .codex, .cursor, .antigravity]
    static let maximumInputSize = 1024 * 1024

    public static func supports(_ service: Assistant) -> Bool { services.contains(service) }

    public static func forward(service: Assistant) {
        guard supports(service), ServicePrivacy.permitsActivity(service),
              let endpoint = ActivityEndpoint.user else { return }
        forward(service: service, input: STDIN_FILENO, endpoint: endpoint, permits: {
            ServicePrivacy.permitsActivity($0)
        })
    }

    public static func listen(receive: @escaping @Sendable (ActivityEvent) -> Void) -> ActivityListener? {
        guard services.contains(where: { ServicePrivacy.permitsActivity($0) }),
              let endpoint = ActivityEndpoint.user else { return nil }
        return ActivityListener(endpoint: endpoint, permits: { ServicePrivacy.permitsActivity($0) }, receive: receive)
    }

    static func forward(service: Assistant, input: Int32, endpoint: ActivityEndpoint, permits: (Assistant) -> Bool) {
        guard let index = services.firstIndex(of: service), permits(service),
              endpoint.validDirectory(), endpoint.validSocket(),
              let payload = readPayload(from: input),
              let socket = endpoint.connect() else { return }
        defer { Darwin.close(socket) }
        let deadline = SocketIO.deadline(milliseconds: 350)
        guard permits(service), SocketIO.sameUser(socket),
              SocketIO.send([UInt8(index)], to: socket, deadline: deadline),
              let key = SocketIO.receive(count: ActivityEvent.digestSize, from: socket, deadline: deadline),
              let event = ActivityEvent.decode(payload, for: service, using: SymmetricKey(data: key)),
              permits(service) else { return }
        _ = SocketIO.send(event.frame, to: socket, deadline: deadline)
    }

    // Oversize or incomplete input is rejected as a whole. No file backs the buffer.
    static func readPayload(from fd: Int32) -> Data? {
        let deadline = SocketIO.deadline(milliseconds: 350)
        var result = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        while SocketIO.ready(fd, for: POLLIN, deadline: deadline) {
            let limit = min(buffer.count, maximumInputSize + 1 - result.count)
            let bytes = Darwin.read(fd, &buffer, limit)
            if bytes == 0 { return result }
            if bytes < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                return nil
            }
            result.append(contentsOf: buffer.prefix(bytes))
            if result.count > maximumInputSize { return nil }
        }
        return nil
    }
}

public final class ActivityListener: Sendable {
    private let source: any DispatchSourceRead
    private let queueKey = DispatchSpecificKey<UInt8>()
    private let closed = DispatchGroup()

    init?(endpoint: ActivityEndpoint, permits: @escaping @Sendable (Assistant) -> Bool,
          receive: @escaping @Sendable (ActivityEvent) -> Void) {
        guard ActivityBridge.services.contains(where: permits),
              let (listener, lock) = endpoint.listen() else { return nil }

        // A separate, ephemeral key for each service and listener lifetime.
        let keys = ActivityBridge.services.map { _ in
            SymmetricKey(size: .bits256).withUnsafeBytes { Array($0) }
        }
        let queue = DispatchQueue(label: "com.cetinhasan.Glint.activity")
        queue.setSpecific(key: queueKey, value: 1)
        let source = DispatchSource.makeReadSource(fileDescriptor: listener, queue: queue)
        self.source = source

        let closed = self.closed
        closed.enter()
        source.setCancelHandler {
            Darwin.close(listener)
            _ = unlink(endpoint.path)
            Darwin.close(lock)
            closed.leave()
        }
        source.setEventHandler { [weak self] in
            guard let self, !self.source.isCancelled else { return }
            let socket = accept(listener, nil, nil)
            guard socket >= 0 else { return }
            defer { Darwin.close(socket) }

            let deadline = SocketIO.deadline(milliseconds: 250)
            guard ActivityBridge.services.contains(where: permits),
                  SocketIO.prepare(socket), SocketIO.sameUser(socket),
                  let request = SocketIO.receive(count: 1, from: socket, deadline: deadline),
                  ActivityBridge.services.indices.contains(Int(request[0])) else { return }
            let index = Int(request[0])
            let service = ActivityBridge.services[index]
            guard permits(service),
                  SocketIO.send(keys[index], to: socket, deadline: deadline),
                  let packet = SocketIO.receive(count: 2 + 2 * ActivityEvent.digestSize, from: socket, deadline: deadline),
                  let event = ActivityEvent(service: service, frame: packet),
                  !self.source.isCancelled, permits(service) else { return }
            receive(event)
        }
        source.activate()
    }

    public func cancel() {
        source.cancel()
        if DispatchQueue.getSpecific(key: queueKey) == nil { closed.wait() }
    }

    deinit { source.cancel() }
}

// confstr uses the OS user directory and does not consult the hook's environment.
struct ActivityEndpoint: Sendable {
    let directory: String

    var path: String { directory + "/socket" }
    private var lockPath: String { directory + "/lock" }

    static var user: Self? {
        let size = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, size) == size,
              let base = String(bytes: buffer.dropLast().map(UInt8.init(bitPattern:)), encoding: .utf8),
              base.first == "/", base.last == "/" else { return nil }
        return Self(directory: base + (ServicePrivacy.isDevelopment ? "glint.dev.activity.v1" : "glint.activity.v1"))
    }

    func validDirectory() -> Bool { validItem(at: directory, type: S_IFDIR, permissions: 0o700) }
    func validSocket() -> Bool { validItem(at: path, type: S_IFSOCK, permissions: 0o600) }

    private func validItem(at path: String, type: mode_t, permissions: mode_t) -> Bool {
        var status = stat()
        return lstat(path, &status) == 0 && status.st_uid == geteuid()
            && status.st_mode & S_IFMT == type
            && status.st_mode & 0o777 == permissions
    }

    func listen() -> (socket: Int32, lock: Int32)? {
        if mkdir(directory, 0o700) != 0 && errno != EEXIST { return nil }
        guard validDirectory() else { return nil }
        let lock = open(lockPath, O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC | O_RDWR, 0o600)
        guard lock >= 0 else { return nil }
        var keepLock = false
        defer { if !keepLock { Darwin.close(lock) } }

        var status = stat()
        guard fstat(lock, &status) == 0, status.st_uid == geteuid(), status.st_nlink == 1,
              status.st_mode & (S_IFMT | 0o777) == (S_IFREG | 0o600),
              flock(lock, LOCK_EX | LOCK_NB) == 0 else { return nil }

        if lstat(path, &status) == 0 {
            guard status.st_uid == geteuid(), status.st_mode & S_IFMT == S_IFSOCK,
                  unlink(path) == 0 else { return nil }
        } else if errno != ENOENT {
            return nil
        }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { if !keepLock { Darwin.close(fd) } }
        guard SocketIO.prepare(fd),
              withAddress({ bind(fd, $0, $1) }) == 0 else { return nil }
        guard chmod(path, 0o600) == 0, Darwin.listen(fd, 32) == 0 else {
            _ = unlink(path)
            return nil
        }
        keepLock = true
        return (fd, lock)
    }

    func connect() -> Int32? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        if SocketIO.prepare(fd), let result = withAddress({ Darwin.connect(fd, $0, $1) }) {
            if result == 0 { return fd }
            if errno == EINPROGRESS,
               SocketIO.ready(fd, for: POLLOUT, deadline: SocketIO.deadline(milliseconds: 100)) {
                var error: Int32 = 0
                var length = socklen_t(MemoryLayout<Int32>.size)
                if getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0, error == 0 { return fd }
            }
        }
        Darwin.close(fd)
        return nil
    }

    private func withAddress<T>(_ operation: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = path.utf8CString
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes.map(UInt8.init(bitPattern:))) }
        let size = MemoryLayout<sockaddr_un>.size - MemoryLayout.size(ofValue: address.sun_path) + bytes.count
        address.sun_len = UInt8(size)
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { operation($0, socklen_t(size)) }
        }
    }
}

private enum SocketIO {
    static func deadline(milliseconds: UInt64) -> UInt64 {
        DispatchTime.now().uptimeNanoseconds + milliseconds * 1_000_000
    }

    static func prepare(_ fd: Int32) -> Bool {
        var enabled: Int32 = 1
        return fcntl(fd, F_SETFD, FD_CLOEXEC) != -1 && fcntl(fd, F_SETFL, O_NONBLOCK) != -1
            && setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size)) == 0
    }

    static func sameUser(_ fd: Int32) -> Bool {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(fd, &uid, &gid) == 0 && uid == geteuid()
    }

    static func ready(_ fd: Int32, for events: Int32, deadline: UInt64) -> Bool {
        var descriptor = pollfd(fd: fd, events: Int16(events), revents: 0)
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline else { return false }
            let milliseconds = Int32((deadline - now + 999_999) / 1_000_000)
            let status = poll(&descriptor, 1, milliseconds)
            if status > 0 {
                // A pipe may report HUP with unread bytes or when it has reached EOF.
                return descriptor.revents & Int16(events | (events == POLLIN ? POLLHUP : 0)) != 0
            }
            if status == 0 || errno != EINTR { return false }
        }
    }

    static func send(_ bytes: [UInt8], to fd: Int32, deadline: UInt64) -> Bool {
        bytes.withUnsafeBytes { buffer in
            transfer(fd, count: buffer.count, events: POLLOUT, deadline: deadline) { offset in
                Darwin.send(fd, buffer.baseAddress!.advanced(by: offset), buffer.count - offset, 0)
            }
        }
    }

    static func receive(count: Int, from fd: Int32, deadline: UInt64) -> [UInt8]? {
        var result = [UInt8](repeating: 0, count: count)
        let complete = result.withUnsafeMutableBytes { buffer in
            transfer(fd, count: count, events: POLLIN, deadline: deadline) { offset in
                Darwin.recv(fd, buffer.baseAddress!.advanced(by: offset), count - offset, 0)
            }
        }
        return complete ? result : nil
    }

    private static func transfer(_ fd: Int32, count: Int, events: Int32, deadline: UInt64,
                                 operation: (Int) -> Int) -> Bool {
        var offset = 0
        while offset < count, ready(fd, for: events, deadline: deadline) {
            let bytes = operation(offset)
            if bytes > 0 {
                offset += bytes
            } else if bytes == 0 || (errno != EAGAIN && errno != EINTR) {
                return false
            }
        }
        return offset == count
    }
}
