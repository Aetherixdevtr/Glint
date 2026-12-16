import Darwin
import Foundation
import Testing
@testable import GlintCore

struct ClaudeBridgeTests {
    @Test func ignoresOversizedFrameUntilItsTerminator() {
        var frames = ClaudeBridge.Frames()
        let oversized = Array(repeating: UInt8(ascii: "x"), count: 512)
        #expect(frames.append(oversized[...]).isEmpty)
        let suffix = Array("not a packet\nvalid\npar".utf8)
        #expect(frames.append(suffix[...]) == [Data("valid".utf8)])
        let next = Array("tial\n".utf8)
        #expect(frames.append(next[...]) == [Data("partial".utf8)])
    }

    @Test func syntheticStatusLineRoundTripsThroughPrivatePipe() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(ClaudeBridge.listen(in: directory, permitted: { false }) { _ in } == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)

        let (values, continuation) = AsyncStream<Reading>.makeStream()
        let receiver = try #require(ClaudeBridge.listen(in: directory, permitted: { true }) {
            continuation.yield($0)
        })
        let timeout = Task {
            try await Task.sleep(for: .seconds(2))
            continuation.finish()
        }
        defer {
            receiver.cancel()
            timeout.cancel()
            continuation.finish()
        }
        let statusLine = Data(#"""
        {"session_id":"synthetic-session","rate_limits":{"five_hour":{"used_percentage":25.5},
        "seven_day":{"used_percentage":100},"spend_limit":{"used_percentage":80}}}
        """#.utf8)
        let reading = try #require(LimitParser.parse(statusLine, for: .claude))
        let packet = try #require(ClaudeBridge.packet(reading))
        let writer = try #require(ClaudeBridge.openPipe(in: directory, reader: false))
        defer { close(writer) }
        let sent = packet.withUnsafeBytes { write(writer, $0.baseAddress, $0.count) }
        #expect(sent == packet.count)
        var iterator = values.makeAsyncIterator()
        #expect(await iterator.next()?.limits.map(\.percent) == [75, 0])
    }
}
