import Darwin
import Foundation
import libzstd

/// Local Claude Desktop quota snapshots only. No use of browser profiles or login data.
public enum ClaudeDesktopCache {
    public struct Snapshot: Sendable {
        // Chromium can create just the key and write the actual quota later.
        public let reading: Reading?
        public let file: URL
        // Swift's per-process hash separates histories without retaining the workspace ID.
        public let account: Int

        public func current(replacing previous: Reading?, account previousAccount: Int?, now: Date) -> Reading? {
            guard previousAccount == account, let previous, !previous.current(at: now).isEmpty,
                  previous.time > (reading?.time ?? .distantPast) else { return reading }
            return previous
        }
    }

    private static let maxBytes = 256 * 1024
    private static let endpoint = "https://claude.ai/api/organizations/"
    private static let suffix = "/usage"

    public static var directory: URL { directory(in: FileManager.default.homeDirectoryForCurrentUser) }

    // Newer Claude Desktop builds keep the HTTP cache in Cache.noindex. Older ones use Cache.
    static func directory(in home: URL) -> URL {
        let support = home.appendingPathComponent("Library/Application Support/Claude")
        let current = support.appendingPathComponent("Cache.noindex/Cache_Data")
        var info = stat()
        if lstat(current.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR { return current }
        return support.appendingPathComponent("Cache/Cache_Data")
    }

    public static func read(cancelled: () -> Bool) -> Snapshot? {
        inspect(cancelled: cancelled)?.snapshot
    }

    public struct Inspection: Sendable {
        public let snapshot: Snapshot?
        public let files: Set<URL>
    }

    public static func inspect(cancelled: () -> Bool) -> Inspection? {
        guard ServicePrivacy.claudeSource()?.includesDesktop == true else { return nil }
        var files = Set<URL>()
        let snapshot = scan(directory, now: Date(), cancelled: cancelled) { files.insert($0) }
        guard !cancelled(), ServicePrivacy.claudeSource()?.includesDesktop == true else { return nil }
        return Inspection(snapshot: snapshot, files: files)
    }

    public enum Change: Sendable, Equatable { case directory, file }

    public static func watch(onChange: @escaping @Sendable (Change) -> Void) -> Watch? {
        guard ServicePrivacy.claudeSource()?.includesDesktop == true else { return nil }
        return Watch(resolveDirectory: { ClaudeDesktopCache.directory }, onChange: onChange)
    }

    /// A directory watches for entry changes and known quota inodes watch for in-place writes.
    public final class Watch {
        private struct Target: Equatable {
            let url: URL
            let device: dev_t
            let inode: ino_t
        }

        private struct Observer {
            let target: Target
            let source: DispatchSourceFileSystemObject
        }

        private let resolveDirectory: () -> URL
        private let onChange: @Sendable (Change) -> Void
        private var parent: Observer?
        private var files: [URL: Observer] = [:]

        init(resolveDirectory: @escaping () -> URL, onChange: @escaping @Sendable (Change) -> Void) {
            self.resolveDirectory = resolveDirectory
            self.onChange = onChange
            update()
        }

        @discardableResult public func update(files confirmedFiles: Set<URL> = []) -> Bool {
            var changed = false
            // Claude can migrate its cache while Glint is still running.
            let directory = resolveDirectory()
            let next = nearestDirectory(to: directory)
            if parent?.target != next {
                parent?.source.cancel()
                parent = nil
                if let next, let source = observe(next.url, onChange: { [onChange] in onChange(.directory) }) {
                    parent = Observer(target: next, source: source)
                    changed = true
                }
            }
            for (file, observer) in files where file.deletingLastPathComponent().path != directory.path || Self.target(file, ofType: S_IFREG) != observer.target {
                observer.source.cancel()
                files[file] = nil
            }
            for file in confirmedFiles where files[file] == nil {
                guard file.deletingLastPathComponent().path == directory.path,
                      let target = Self.target(file, ofType: S_IFREG),
                      let source = observe(file, onChange: { [onChange] in onChange(.file) }) else { continue }
                files[file] = Observer(target: target, source: source)
                changed = true
            }
            return changed
        }

        private func nearestDirectory(to directory: URL) -> Target? {
            var ancestor = directory
            while true {
                if let target = Self.target(ancestor, ofType: S_IFDIR) { return target }
                let parent = ancestor.deletingLastPathComponent()
                guard ancestor.path != parent.path else { return nil }
                ancestor = parent
            }
        }

        private static func target(_ url: URL, ofType type: mode_t) -> Target? {
            var info = stat()
            guard url.resolvingSymlinksInPath().path == url.path, lstat(url.path, &info) == 0,
                  (info.st_mode & S_IFMT) == type else { return nil }
            return Target(url: url, device: info.st_dev, inode: info.st_ino)
        }

        deinit {
            parent?.source.cancel()
            for file in files.values { file.source.cancel() }
        }
    }

    static func observe(_ url: URL, onChange: @escaping @Sendable () -> Void) -> DispatchSourceFileSystemObject? {
        guard url.resolvingSymlinksInPath().path == url.path else { return nil }
        let fd = open(url.path, O_EVTONLY | O_CLOEXEC | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .rename, .delete, .revoke], queue: .main)
        source.setCancelHandler { close(fd) }
        source.setEventHandler(handler: onChange)
        source.resume()
        return source
    }

    static func scan(_ directory: URL, now: Date, cancelled: () -> Bool, matched: (URL) -> Void = { _ in }) -> Snapshot? {
        guard !cancelled(), directory.resolvingSymlinksInPath().path == directory.path,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return nil }
        let dir = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        var newest: Snapshot?
        var ambiguous = false
        for name in names {
            if cancelled() { return nil }
            guard name.utf8.count == 18, name.hasSuffix("_0"), name.prefix(16).allSatisfy(\.isHexDigit) else { continue }
            var info = stat()
            guard fstatat(dir, name, &info, AT_SYMLINK_NOFOLLOW) == 0, recent(info, now) else { continue }
            guard let snapshot = entry(dir, directory, name, now, matched: matched) else { continue }
            // Never guess between two recent workspaces or mix their windows.
            if let newest, newest.account != snapshot.account { ambiguous = true }
            if newest == nil || (snapshot.reading?.time ?? .distantPast) > (newest?.reading?.time ?? .distantPast) {
                newest = snapshot
            }
        }
        return ambiguous ? nil : newest
    }

    private static func recent(_ file: stat, _ now: Date) -> Bool {
        let age = now.timeIntervalSince1970 - Double(file.st_mtimespec.tv_sec)
        return (file.st_mode & S_IFMT) == S_IFREG && file.st_uid == geteuid() && file.st_nlink == 1
            && (72...maxBytes).contains(Int(file.st_size)) && age >= -5 && age < 900
    }

    // Chromium Simple Cache layout: 24-byte header, key, body, EOF, HTTP metadata,
    // optional key digest, EOF. Read the body only after matching the exact usage path.
    private static func entry(_ dir: Int32, _ directory: URL, _ name: String, _ now: Date,
                              matched: (URL) -> Void) -> Snapshot? {
        let fd = openat(dir, name, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, recent(info, now) else { return nil }
        let size = Int(info.st_size)
        func bytes(_ start: Int, _ length: Int) -> Data? {
            guard start >= 0, length > 0, start + length <= size else { return nil }
            var data = Data(count: length)
            let n = data.withUnsafeMutableBytes { pread(fd, $0.baseAddress, length, off_t(start)) }
            return n == length ? data : nil
        }
        func word(_ offset: Int) -> Int? {
            bytes(offset, 4)?.withUnsafeBytes { Int(UInt32(littleEndian: $0.loadUnaligned(as: UInt32.self))) }
        }
        let magic = Data([0xd8, 0x41, 0x0d, 0x97, 0x45, 0x6f, 0xfa, 0xf4])
        let urlLength = endpoint.utf8.count + 36 + suffix.utf8.count
        guard bytes(0, 8) == Data([0x30, 0x5c, 0x72, 0xa7, 0x1b, 0x6d, 0xfb, 0xfc]),
              let length = word(12), (urlLength...2048).contains(length) else { return nil }
        let start = 24 + length
        guard let key = bytes(24, length), let account = usageAccount(key) else { return nil }
        let file = directory.appendingPathComponent(name)
        matched(file)
        func snapshot(_ reading: Reading?) -> Snapshot? {
            var current = stat()
            guard fstatat(dir, name, &current, AT_SYMLINK_NOFOLLOW) == 0, recent(current, now),
                  current.st_dev == info.st_dev, current.st_ino == info.st_ino, current.st_size == info.st_size,
                  current.st_mtimespec.tv_sec == info.st_mtimespec.tv_sec,
                  current.st_mtimespec.tv_nsec == info.st_mtimespec.tv_nsec,
                  current.st_ctimespec.tv_sec == info.st_ctimespec.tv_sec,
                  current.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec else { return nil }
            return Snapshot(reading: reading, file: file, account: account)
        }
        guard bytes(size - 24, 8) == magic, let flags = word(size - 16),
              let metadataSize = word(size - 8), metadataSize <= 32768 else { return snapshot(nil) }
        let metadata = size - 24 - (flags & 2 == 0 ? 0 : 32) - metadataSize
        let end = metadata - 24
        guard end > start, bytes(end, 8) == magic,
              let headers = bytes(metadata, metadataSize) else { return snapshot(nil) }
        guard let date = httpDate(headers),
              now.timeIntervalSince(date) < 900, now.timeIntervalSince(date) >= -5,
              let body = bytes(start, end - start), let reading = parse(body, date: date, now: now)
        else { return nil }
        return snapshot(reading)
    }

    static func usageAccount(_ key: Data) -> Int? {
        // A cache key can prefix the URL with a network isolation key.
        guard let text = String(data: key, encoding: .utf8),
              let index = text.range(of: endpoint, options: .backwards)?.lowerBound else { return nil }
        let prefix = text[..<index]
        guard prefix.isEmpty || prefix == "1/0/" || prefix == "0/0/" || prefix.last == " " else { return nil }
        // Newer Claude Desktop builds add query parameters. The path itself must still match.
        let value = text[index...].dropFirst(endpoint.count).prefix { $0 != "?" }
        guard value.hasSuffix(suffix), value.utf8.count == 36 + suffix.utf8.count,
              let id = UUID(uuidString: String(value.dropLast(suffix.count))) else { return nil }
        return id.hashValue
    }

    static func httpDate(_ headers: Data) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        var date: Date?
        for field in headers.split(separator: 0) {
            guard String(decoding: field.prefix(5), as: UTF8.self).lowercased() == "date:" else { continue }
            let raw = String(decoding: field.dropFirst(5), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard date == nil, let parsed = formatter.date(from: raw) else { return nil }
            date = parsed
        }
        return date
    }

    private static func unpack(_ body: Data) -> Data? {
        guard body.starts(with: [0x28, 0xb5, 0x2f, 0xfd]) else { return body }
        var output = Data(count: maxBytes)
        let count = output.withUnsafeMutableBytes { dst in
            body.withUnsafeBytes { src in
                ZSTD_decompress(dst.baseAddress, dst.count, src.baseAddress, src.count)
            }
        }
        guard ZSTD_isError(count) == 0, count > 0, count <= maxBytes else { return nil }
        return output.prefix(count)
    }

    private struct Usage: Decodable {
        struct Window: Decodable {
            var kind: String?
            var percent: Double?
            var utilization: Double?
            var used_percentage: Double?
            var resets_at: String?
        }
        var limits: [Window]?
        var five_hour: Window?
        var seven_day: Window?
    }

    static func parse(_ body: Data, date: Date, now: Date) -> Reading? {
        guard body.count <= maxBytes, let json = unpack(body),
              let usage = try? JSONDecoder().decode(Usage.self, from: json) else { return nil }
        var periods = [String: [String: Any]]()
        for (key, kind, fallback) in [("five_hour", "session", usage.five_hour),
                                      ("seven_day", "weekly_all", usage.seven_day)] {
            let matches = usage.limits?.filter { $0.kind == kind || $0.kind == key } ?? []
            guard matches.count <= 1, let row = matches.first ?? fallback,
                  let used = row.percent ?? row.utilization ?? row.used_percentage,
                  (0...100).contains(used) else { continue }
            var fields: [String: Any] = ["used_percentage": used]
            fields["resets_at"] = row.resets_at
            periods[key] = fields
        }
        guard let payload = try? JSONSerialization.data(withJSONObject: ["rate_limits": periods]),
              let result = LimitParser.parse(payload, for: .claude, now: date) else { return nil }
        let current = result.current(at: now)
        return current.isEmpty ? nil : Reading(time: date, limits: current)
    }
}
