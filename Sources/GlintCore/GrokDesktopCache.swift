import Darwin
import Foundation

public enum GrokSource: String, Sendable {
    case automatic, agentHost, desktop

    public func resolve(agent: () -> Reading?, desktop: () -> GrokSample?,
                        cancelled: () -> Bool) -> GrokSample? {
        guard !cancelled() else { return nil }
        if self != .desktop, let reading = agent() {
            return cancelled() ? nil : .agentHost(reading)
        }
        guard self != .agentHost, !cancelled() else { return nil }
        let result = desktop()
        return cancelled() ? nil : result
    }
}

public enum GrokSample: Sendable {
    case agentHost(Reading)
    case desktop(Reading, account: Int)
    case ambiguous

    public var reading: Reading? {
        switch self {
        case .agentHost(let reading), .desktop(let reading, _): reading
        case .ambiguous: nil
        }
    }
}

public enum GrokDesktopCache {
    // Grok Bot 1.11.3 stores one v3 weekly quota record per account or team.
    private struct Record: Decodable {
        let schemaVersion: Int
        let value: Value
        struct Value: Decodable {
            let kind: String
            let selectedTeamId: Int?
            let expiresAtMs: Double
            let reading: Measurement
        }
        struct Measurement: Decodable {
            let readAtMs: Double
            let usage: Usage
        }
        struct Usage: Decodable {
            let percentUsed: Double
            let nextResetMs: Double?
            let hasNonZeroIncludedLimit: Bool
        }
    }

    public static func read(cancelled: () -> Bool) -> GrokSample? {
        guard let mode = ServicePrivacy.grokSource(), mode != .agentHost else { return nil }
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Grok Bot/sand-client-persistence")
        return read(in: directory, now: Date()) { cancelled() || ServicePrivacy.grokSource() != mode }
    }

    static func read(in directory: URL, now: Date, cancelled: () -> Bool) -> GrokSample? {
        guard !cancelled() else { return nil }
        let dir = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW_ANY)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return nil }
        var matches = names.lazy.filter(isWeeklyRecord).makeIterator()
        guard let name = matches.next() else { return nil }
        guard matches.next() == nil else { return .ambiguous }
        guard !cancelled() else { return nil }
        let fd = openat(dir, name, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_nlink == 1,
              info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
              (1...32768).contains(info.st_size), !cancelled() else { return nil }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        guard let data = try? handle.read(upToCount: Int(info.st_size) + 1), data.count == info.st_size,
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.schemaVersion == 3, record.value.kind == "present", !cancelled() else { return nil }
        let value = record.value
        let usage = value.reading.usage
        let time = Date(timeIntervalSince1970: value.reading.readAtMs / 1000)
        let expires = Date(timeIntervalSince1970: value.expiresAtMs / 1000)
        let reset = usage.nextResetMs.map { Date(timeIntervalSince1970: $0 / 1000) }
        guard usage.hasNonZeroIncludedLimit, (0...100).contains(usage.percentUsed),
              time <= now.addingTimeInterval(5), expires >= time,
              now.timeIntervalSince(time) <= 7 * 86400,
              reset.map({ $0 > now && $0.timeIntervalSince(time) <= 8 * 86400 }) ?? true else { return nil }
        let limit = Limit(id: "Haftalık", title: "Haftalık", remaining: 100 - usage.percentUsed, reset: reset)
        let reading = Reading(time: time, limits: [limit], expiresAt: expires)
        guard !reading.lastKnown(at: now).isEmpty else { return nil }
        var hash = Hasher()
        hash.combine(name)
        hash.combine(value.selectedTeamId)
        return .desktop(reading, account: hash.finalize())
    }

    // Only decode the filenames of account slices. Never open other blobs or hashed keys.
    private static func isWeeklyRecord(_ name: String) -> Bool {
        guard name.hasPrefix("onqw4zbomnwgszlooqxhg3djmnss4yldmnxxk3tu"),
              name.hasSuffix(".blob"), name.utf8.count <= 240 else { return false }
        var bytes = [UInt8]()
        var buffer: UInt16 = 0
        var bits = 0
        for char in name.dropLast(5).utf8 {
            let digit: UInt8
            switch char {
            case 97...122: digit = char - 97
            case 50...55: digit = char - 50 + 26
            default: return false
            }
            buffer = (buffer << 5) | UInt16(digit)
            bits += 5
            if bits >= 8 {
                bits -= 8
                bytes.append(UInt8(truncatingIfNeeded: buffer >> bits))
            }
        }
        guard bits < 5, buffer & ((1 << bits) - 1) == 0,
              let key = String(bytes: bytes, encoding: .utf8) else { return false }
        return key.wholeMatch(of: /sand\.client\.slice\.account\.[a-zA-Z0-9_%~-]+(?:\.team\.[0-9]+)?\.weekly-usage\.cache/) != nil
    }
}
