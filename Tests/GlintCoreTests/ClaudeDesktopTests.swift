import Foundation
import Testing
@testable import GlintCore

struct ClaudeDesktopTests {
    @Test func desktopRequiresIndependentConsent() throws {
        let domain = "glint.tests." + UUID().uuidString
        let prefs = try #require(UserDefaults(suiteName: domain))
        defer { prefs.removePersistentDomain(forName: domain) }
        let consent = ServicePrivacy.key(.claude)
        #expect(ServicePrivacy.claudeSource(domain: domain) == nil)
        prefs.set(true, forKey: consent)
        #expect(ServicePrivacy.claudeSource(domain: domain) == .cli)
        prefs.set("unknown", forKey: ServicePrivacy.claudeSourceKey)
        #expect(ServicePrivacy.claudeSource(domain: domain) == nil)
        prefs.set("desktop", forKey: ServicePrivacy.claudeSourceKey)
        #expect(ServicePrivacy.claudeSource(domain: domain) == .desktop)
        #expect(ServicePrivacy.claudeSource(domain: domain)?.includesCLI == false)
        prefs.set("automatic", forKey: ServicePrivacy.claudeSourceKey)
        #expect(ServicePrivacy.claudeSource(domain: domain)?.includesCLI == true)
        #expect(ServicePrivacy.claudeSource(domain: domain)?.includesDesktop == true)
        prefs.set(false, forKey: consent)
        #expect(ServicePrivacy.claudeSource(domain: domain) == nil)
    }

    private let base = "https://claude.ai/api/organizations/"
    private let org = "11111111-1111-1111-1111-111111111111"

    @Test func chromiumDatesAndMissingMetadata() {
        let expected = Date(timeIntervalSince1970: 0)
        for header in ["date:Thu, 01 Jan 1970 00:00:00 GMT", "Date: Thu, 01 Jan 1970 00:00:00 GMT",
                       "DATE:\tThu, 01 Jan 1970 00:00:00 GMT\r\n"] {
            let metadata = Data(("HTTP/1.1 200 OK\0" + header + "\0").utf8)
            #expect(ClaudeDesktopCache.httpDate(metadata) == expected)
        }
        #expect(ClaudeDesktopCache.httpDate(Data("HTTP/1.1 200 OK\0".utf8)) == nil)
        #expect(ClaudeDesktopCache.httpDate(Data("date: malformed\0".utf8)) == nil)
        #expect(ClaudeDesktopCache.httpDate(Data("date: Thu, 01 Jan 1970 00:00:00 GMT\0date: Thu, 01 Jan 1970 00:00:00 GMT\0".utf8)) == nil)
    }

    @Test func matchesOnlyTheQuotaResource() {
        let url = base + org + "/usage"
        for key in [url, "1/0/" + url, "1/0/_dk_https://claude.ai https://claude.ai " + url,
                    url + "?via=a&pace=b", "1/0/" + url + "?skip_spend=true"] {
            #expect(ClaudeDesktopCache.usageAccount(Data(key.utf8)) != nil)
        }
        for key in [url + "/anything", url + "/anything?via=a", url + "_other?via=a", url + "?next=" + url,
                    base + "wrong/usage", "https://other.test/" + url,
                    base + org + "/chat_conversations", "http://claude.ai/api/organizations/" + org + "/usage"] {
            #expect(ClaudeDesktopCache.usageAccount(Data(key.utf8)) == nil)
        }
    }

    @Test func plainWindowsHaveAbsoluteExpiry() throws {
        let now = Date()
        let date = ISO8601DateFormatter().string(from: now.addingTimeInterval(60))
        let json = Data("""
        {"five_hour":{"utilization":25.6,"resets_at":"\(date)"},"seven_day":{"used_percentage":100}}
        """.utf8)
        let result = try #require(ClaudeDesktopCache.parse(json, date: now, now: now))
        #expect(result.limits.map(\.percent) == [74, 0])
        #expect(result.current(at: now.addingTimeInterval(61)).map(\.percent) == [0])
        #expect(ClaudeDesktopCache.parse(json, date: now, now: now.addingTimeInterval(900)) == nil)
        let malformed = [#"{"five_hour":{"utilization":-1}}"#, #"{"seven_day":{"utilization":true}}"#,
                         #"{"limits":[{"kind":"weekly_scoped","percent":10}]}"#,
                         #"{"limits":[{"kind":"session","percent":10},{"kind":"session","percent":80}]}"#,
                         #"{"five_hour":{"utilization":25,"resets_at":"bad"}}"#]
        for sample in malformed {
            #expect(ClaudeDesktopCache.parse(Data(sample.utf8), date: now, now: now) == nil)
        }
        #expect(ClaudeDesktopCache.parse(Data([0x28,0xb5,0x2f,0xfd]), date: now, now: now) == nil)
    }

    // Synthetic Chromium Simple Cache entry. The zstd fixture contains session 38%,
    // weekly_all 25% and a separate weekly_scoped 8% window that must be ignored.
    private func fixture(account: String, date: Date?, digest: Bool, query: String = "") throws -> Data {
        let body = try #require(Data(base64Encoded: "KLUv/QRYxQIAMkUSGICpOowGXtCWPOLis9lvIisCIUIOlEzcCG/wCDpbZwOFqikJTT9ivK8aAvqHbMeUTQ8CQDf1YzjzsFq5+zUaqUx2AvS2LKTaBQQQBYkrxsOYo64FFIX6R+0="))
        let key = Data(("1/0/" + base + account + "/usage" + query).utf8)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let dateHeader = date.map { "Date: \(format.string(from: $0))\0" } ?? ""
        let metadata = Data(("HTTP/1.1 200 OK\0" + dateHeader + "\0").utf8)
        func bytes<T: FixedWidthInteger>(_ n: T) -> Data { withUnsafeBytes(of: n.littleEndian) { Data($0) } }
        let magic = bytes(UInt64(0xf4fa6f45970d41d8))
        var entry = bytes(UInt64(0xfcfb6d1ba7725c30))
        entry += bytes(UInt32(5)) + bytes(UInt32(key.count)) + Data(count: 8)
        entry += key + body + magic + Data(count: 16)
        entry += metadata + Data(count: digest ? 32 : 0)
        entry += magic + bytes(UInt32(digest ? 2 : 0)) + Data(count: 4)
        entry += bytes(UInt32(metadata.count)) + Data(count: 4)
        return entry
    }

    @Test func pendingEntryRetainsOnlyFreshSameWorkspaceData() async throws {
        let dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("aaaaaaaaaaaaaaaa_0")
        let now = Date()
        let valid = try fixture(account: org, date: now, digest: true)
        try valid.write(to: file)
        let previous = try #require(ClaudeDesktopCache.scan(dir, now: now, cancelled: { false }))
        let reading = try #require(previous.reading)
        let header = valid.prefix(24 + ("1/0/" + base + org + "/usage").utf8.count)
        try header.write(to: file)
        let pending = try #require(ClaudeDesktopCache.scan(dir, now: now, cancelled: { false }))
        #expect(pending.reading == nil)
        #expect(pending.current(replacing: reading, account: previous.account, now: now)?.time == reading.time)
        #expect(pending.current(replacing: reading, account: previous.account &+ 1, now: now) == nil)
        #expect(pending.current(replacing: reading, account: previous.account, now: now.addingTimeInterval(900)) == nil)
        let (events, continuation) = AsyncStream<Void>.makeStream()
        let watcher = ClaudeDesktopCache.Watch(resolveDirectory: { dir }) { _ in continuation.yield(()) }
        #expect(watcher.update(files: [pending.file]))
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            continuation.finish()
        }
        defer {
            withExtendedLifetime(watcher) {}
            timeout.cancel()
            continuation.finish()
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: valid.dropFirst(header.count))
        var iterator = events.makeAsyncIterator()
        let signal = await iterator.next() != nil
        #expect(signal)
        #expect(ClaudeDesktopCache.scan(dir, now: Date(), cancelled: { false })?.reading?.limits.count == 2)
    }

    @Test func watcherFindsNewDirectoriesAndTracksReplacedFiles() async throws {
        let parent = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: parent) }
        let dir = parent.appendingPathComponent("Cache_Data")
        let file = dir.appendingPathComponent("ab12000000000000_0")
        let (events, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let watcher = ClaudeDesktopCache.Watch(resolveDirectory: { dir }) { _ in continuation.yield(()) }
        let timeout = Task {
            try await Task.sleep(for: .seconds(5))
            continuation.finish()
        }
        defer {
            withExtendedLifetime(watcher) {}
            timeout.cancel()
            continuation.finish()
        }
        var iterator = events.makeAsyncIterator()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        #expect(await iterator.next() != nil)
        #expect(watcher.update())
        #expect(!watcher.update())

        let now = Date()
        try fixture(account: org, date: now, digest: false).write(to: file, options: .atomic)
        #expect(await iterator.next() != nil)
        let first = try #require(ClaudeDesktopCache.scan(dir, now: now, cancelled: { false }))
        try fixture(account: "22222222-2222-2222-2222-222222222222", date: now, digest: false).write(to: file, options: .atomic)
        #expect(await iterator.next() != nil)
        let replaced = try #require(ClaudeDesktopCache.scan(dir, now: now, cancelled: { false }))
        #expect(replaced.account != first.account)
        try FileManager.default.moveItem(at: dir, to: parent.appendingPathComponent("OldCache"))
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        #expect(await iterator.next() != nil)
        #expect(watcher.update())
    }

    @Test func watcherFollowsCacheMigrationAndIgnoresStaleFiles() throws {
        let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let legacy = ClaudeDesktopCache.directory(in: home)
        let current = home.appendingPathComponent("Library/Application Support/Claude/Cache.noindex/Cache_Data")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let oldFile = legacy.appendingPathComponent("ab12000000000000_0")
        try Data([1]).write(to: oldFile)
        let watcher = ClaudeDesktopCache.Watch(resolveDirectory: { ClaudeDesktopCache.directory(in: home) }) { _ in }
        #expect(watcher.update(files: [oldFile]))
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        #expect(watcher.update())
        #expect(!watcher.update(files: [oldFile]))
        try FileManager.default.removeItem(at: current)
        #expect(watcher.update())
        #expect(watcher.update(files: [oldFile]))
    }

    @Test func prefersTheCurrentCacheDirectory() throws {
        let home = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        let support = home.appendingPathComponent("Library/Application Support/Claude")
        let legacy = support.appendingPathComponent("Cache/Cache_Data")
        let current = support.appendingPathComponent("Cache.noindex/Cache_Data")
        defer { try? FileManager.default.removeItem(at: home) }
        #expect(ClaudeDesktopCache.directory(in: home).path == legacy.path)
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        #expect(ClaudeDesktopCache.directory(in: home).path == legacy.path)
        try FileManager.default.createDirectory(at: current, withIntermediateDirectories: true)
        #expect(ClaudeDesktopCache.directory(in: home).path == current.path)

        let now = Date()
        try fixture(account: org, date: now, digest: false, query: "?via=a&pace=b")
            .write(to: current.appendingPathComponent("ab12000000000000_0"))
        let found = ClaudeDesktopCache.scan(ClaudeDesktopCache.directory(in: home), now: now, cancelled: { false })
        #expect(found?.reading?.limits.count == 2)
    }

    @Test func boundedLocalCacheRead() throws {
        let dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let now = Date()
        let first = dir.appendingPathComponent("aaaaaaaaaaaaaaaa_0")
        let second = dir.appendingPathComponent("bbbbbbbbbbbbbbbb_0")
        func scan() -> Reading? {
            ClaudeDesktopCache.scan(dir, now: now, cancelled: { false })?.reading
        }
        for digest in [true, false] {
            let valid = try fixture(account: org, date: now.addingTimeInterval(-120), digest: digest)
            try valid.write(to: first)
            let reading = try #require(scan())
            #expect(reading.limits.map(\.percent) == [62, 75])
            #expect(abs(reading.time.timeIntervalSince(now) + 120) < 1.1)
            #expect(ClaudeDesktopCache.scan(dir, now: now, cancelled: { true }) == nil)
            try valid.dropLast(5).write(to: first)
            #expect(scan() == nil)
        }
        try fixture(account: org, date: now.addingTimeInterval(-910), digest: true).write(to: first)
        #expect(scan() == nil)
        try fixture(account: org, date: nil, digest: true).write(to: first)
        #expect(scan() == nil)
        try fixture(account: org, date: now, digest: true).write(to: first)
        try fixture(account: UUID().uuidString, date: now, digest: false).write(to: second)
        #expect(scan() == nil)
        try FileManager.default.removeItem(at: first)
        let ignored = dir.appendingPathComponent("ignored")
        try FileManager.default.moveItem(at: second, to: ignored)
        try FileManager.default.createSymbolicLink(at: first, withDestinationURL: ignored)
        #expect(scan() == nil)
    }
}
