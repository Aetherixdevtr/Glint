import Foundation
import Darwin

/// A private named pipe has a filesystem entry, but the payload lives only in memory.
/// The writer never forwards Claude's original status line or any arbitrary text.
public enum ClaudeBridge {
    public static let inputLimit = 256 * 1024
    private static let name = ServicePrivacy.isDevelopment ? "glint.dev.claude.v1" : "com.cetinhasan.glint.claude.v1"
    private static let packetLimit = 512

    // LaunchServices and a terminal shell can supply different values for TMPDIR.
    static func userTemporaryDirectory() -> URL? {
        let count = confstr(_CS_DARWIN_USER_TEMP_DIR, nil, 0)
        guard count > 1 else { return nil }
        var bytes = [CChar](repeating: 0, count: count)
        guard confstr(_CS_DARWIN_USER_TEMP_DIR, &bytes, count) == count,
              let path = String(bytes: bytes.dropLast().map(UInt8.init(bitPattern:)), encoding: .utf8),
              path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
    }

    static func openPipe(in directory: URL, reader: Bool) -> Int32? {
        let dir = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        var parent = stat()
        guard fstat(dir, &parent) == 0, parent.st_uid == geteuid(), parent.st_mode & 0o077 == 0 else { return nil }
        if reader, mkfifoat(dir, name, 0o600) != 0, errno != EEXIST { return nil }
        var expected = stat()
        guard fstatat(dir, name, &expected, AT_SYMLINK_NOFOLLOW) == 0, privatePipe(expected) else { return nil }
        let fd = openat(dir, name, (reader ? O_RDWR : O_WRONLY) | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var entry = stat()
        guard fstat(fd, &entry) == 0, privatePipe(entry),
              entry.st_ino == expected.st_ino, entry.st_dev == expected.st_dev else {
            close(fd)
            return nil
        }
        return fd
    }

    private static func privatePipe(_ entry: stat) -> Bool {
        (entry.st_mode & S_IFMT) == S_IFIFO && entry.st_uid == geteuid()
            && entry.st_nlink == 1 && entry.st_mode & 0o777 == 0o600
    }

    static func packet(_ reading: Reading) -> Data? {
        var periods = [String: [String: Double]]()
        for value in reading.limits where value.id == "five_hour" || value.id == "seven_day" {
            var row = ["used_percentage": 100 - value.remaining]
            row["resets_at"] = value.reset?.timeIntervalSince1970
            periods[value.id] = row
        }
        guard !periods.isEmpty, var data = try? JSONEncoder().encode(["rate_limits": periods]),
              data.count < packetLimit else { return nil }
        data.append(10)
        return data
    }

    public static func forwardStatus() {
        guard ServicePrivacy.claudeSource()?.includesCLI == true,
              let directory = userTemporaryDirectory(),
              let fd = openPipe(in: directory, reader: false) else { return }
        defer { close(fd) }
        var input = Data()
        do {
            while input.count <= inputLimit {
                guard let chunk = try FileHandle.standardInput.read(upToCount: min(8192, inputLimit + 1 - input.count)),
                      !chunk.isEmpty else { break }
                input.append(chunk)
            }
        } catch {
            return
        }
        guard input.count <= inputLimit, let reading = LimitParser.parse(input, for: .claude),
              let data = packet(reading), ServicePrivacy.claudeSource()?.includesCLI == true else { return }
        signal(SIGPIPE, SIG_IGN)
        let count = data.withUnsafeBytes { write(fd, $0.baseAddress, $0.count) }
        if count == data.count {
            print(reading.limits.map { "\($0.title) %\($0.percent)" }.joined(separator: " · "))
        }
    }

    public static func listen(_ receive: @escaping @MainActor (Reading) -> Void) -> DispatchSourceRead? {
        guard let directory = userTemporaryDirectory() else { return nil }
        return listen(in: directory, permitted: { ServicePrivacy.claudeSource()?.includesCLI == true }, receive)
    }

    static func listen(in directory: URL, permitted: @escaping @Sendable () -> Bool,
                       _ receive: @escaping @MainActor (Reading) -> Void) -> DispatchSourceRead? {
        guard permitted(), let fd = openPipe(in: directory, reader: true) else { return nil }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        source.setCancelHandler { close(fd) }
        var frames = Frames()
        source.setEventHandler {
            var buffer = [UInt8](repeating: 0, count: 4096)
            let size = read(fd, &buffer, buffer.count)
            guard size > 0 else { return }
            for packet in frames.append(buffer.prefix(size)) {
                guard permitted(),
                      let reading = LimitParser.parse(packet, for: .claude) else { continue }
                MainActor.assumeIsolated { receive(reading) }
            }
        }
        source.resume()
        return source
    }

    struct Frames {
        private var pending = Data()
        private var discarding = false

        mutating func append(_ bytes: ArraySlice<UInt8>) -> [Data] {
            var packets = [Data]()
            for byte in bytes {
                if byte == 10 {
                    if !discarding, !pending.isEmpty { packets.append(pending) }
                    pending.removeAll(keepingCapacity: true)
                    discarding = false
                } else if !discarding {
                    if pending.count == packetLimit - 1 {
                        pending.removeAll(keepingCapacity: true)
                        discarding = true
                    } else {
                        pending.append(byte)
                    }
                }
            }
            return packets
        }
    }
}
