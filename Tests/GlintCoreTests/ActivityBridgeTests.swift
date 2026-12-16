import CryptoKit
import Darwin
import Foundation
import Testing
import os
@testable import GlintCore

struct ActivityBridgeTests {
    private let key = SymmetricKey(data: Data(repeating: 5, count: 32))
    private let date = Date(timeIntervalSince1970: 1000)

    @Test func projectedEventsContainOnlyOpaqueIdentifiersAndActivity() throws {
        let first = try #require(decode(.claude, """
            {"hook_event_name":"UserPromptSubmit","session_id":"session-01","prompt_id":"turn-02",
             "prompt":{"nested":"synthetic"},"cwd":"/synthetic","transcript_path":"/synthetic/transcript"}
            """))
        let second = try #require(decode(.claude, """
            {"hook_event_name":"UserPromptSubmit","session_id":"session-01","prompt_id":"turn-02",
             "prompt":false,"last_assistant_message":"synthetic","cwd":false}
            """))
        #expect(first == second)
        #expect(first.kind == .started)
        #expect(first.session.count == 32)
        #expect(first.task?.count == 32)
        #expect(first.session != Data("session-01".utf8))
        #expect(first.task != Data("turn-02".utf8))

        let sameInput = Data("""
            {"hook_event_name":"UserPromptSubmit","session_id":"session-01","prompt_id":"turn-02"}
            """.utf8)
        let other = try #require(ActivityEvent.decode(sameInput, for: .claude, using: SymmetricKey(size: .bits256)))
        #expect(first.session != other.session)
        #expect(first.task != other.task)

        #expect(decode(.claude, #"{"hook_event_name":"SessionStart","session_id":"session-01"}"#) == nil)
        #expect(decode(.claude, #"{"hook_event_name":"Stop","session_id":"/some/path"}"#) == nil)
        #expect(decode(.claude, #"{"prompt":{"session_id":"session-01","hook_event_name":"Stop"}}"#) == nil)
        #expect(decode(.grok, #"{"hook_event_name":"Stop","session_id":"session-01"}"#) == nil)
    }

    @Test func codexTaskCompletionAndClaudeFailurePreserveConcurrentTasks() throws {
        var dashboard = Dashboard(selected: .codex, asOf: date)
        let codexFirst = try #require(decode(.codex, #"{"hook_event_name":"UserPromptSubmit","session_id":"same","turn_id":"a"}"#))
        let codexSecond = try #require(decode(.codex, #"{"hook_event_name":"UserPromptSubmit","session_id":"same","turn_id":"b"}"#))
        let codexWaiting = try #require(decode(.codex, #"{"hook_event_name":"PermissionRequest","session_id":"same","turn_id":"a"}"#))
        let codexResumed = try #require(decode(.codex, #"{"hook_event_name":"PostToolUse","session_id":"same","turn_id":"a"}"#))
        let codexStop = try #require(decode(.codex, #"{"hook_event_name":"Stop","session_id":"same","turn_id":"a"}"#))
        let codexInterrupt = try #require(decode(.codex, #"{"hook_event_name":"Interrupt","session_id":"same","turn_id":"b"}"#))
        let claudeStart = try #require(decode(.claude, #"{"hook_event_name":"UserPromptSubmit","session_id":"same","prompt_id":"a"}"#))
        let claudeAgent = try #require(decode(.claude, #"{"hook_event_name":"SubagentStart","session_id":"same","agent_id":"a"}"#))
        let claudeFailed = try #require(decode(.claude, #"{"hook_event_name":"StopFailure","session_id":"same","prompt_id":"a"}"#))
        let claudeEnd = try #require(decode(.claude, #"{"hook_event_name":"SessionEnd","session_id":"same"}"#))

        dashboard.apply(codexFirst, at: date)
        dashboard.apply(codexSecond, at: date)
        dashboard.apply(codexWaiting, at: date)
        #expect(dashboard.activity(for: .codex) == .waiting)
        dashboard.apply(codexResumed, at: date)
        #expect(dashboard.activity(for: .codex) == .working)
        dashboard.apply(codexStop, at: date)
        dashboard.apply(codexResumed, at: date)
        #expect(dashboard.activity(for: .codex) == .working)

        dashboard.apply(claudeStart, at: date)
        dashboard.apply(claudeAgent, at: date)
        dashboard.apply(claudeFailed, at: date)
        dashboard.selected = .grok
        #expect(dashboard.active == [.claude, .codex])
        dashboard.apply(claudeEnd, at: date)
        #expect(dashboard.activity(for: .claude) == .failed)
        #expect(dashboard.activity(for: .codex) == .working)
        dashboard.apply(codexInterrupt, at: date)
        #expect(dashboard.activity(for: .codex) == .done)
        #expect(dashboard.nextTaskExpiry == date.addingTimeInterval(3))
        dashboard.expireTasks(at: date.addingTimeInterval(3))
        #expect(dashboard.active.isEmpty)
        #expect(dashboard.nextTaskExpiry == nil)
    }

    @Test func cursorAndAntigravityUseDocumentedTerminalStates() throws {
        var dashboard = Dashboard(selected: .cursor, asOf: date)
        let cursorA = try #require(decode(.cursor, #"{"hook_event_name":"beforeSubmitPrompt","conversation_id":"cursor","generation_id":"a"}"#))
        let cursorB = try #require(decode(.cursor, #"{"hook_event_name":"beforeSubmitPrompt","conversation_id":"cursor","generation_id":"b"}"#))
        let aborted = try #require(decode(.cursor, #"{"hook_event_name":"stop","conversation_id":"cursor","generation_id":"a","status":"aborted"}"#))
        let cursorFailed = try #require(decode(.cursor, #"{"hook_event_name":"sessionEnd","session_id":"cursor","reason":"error"}"#))
        let agyStart = try #require(decode(.antigravity, #"{"hookEventName":"PreInvocation","conversationId":"agy","lastUserInput":"synthetic"}"#))
        let agyBusy = try #require(decode(.antigravity, #"{"hookEventName":"Stop","conversationId":"agy","fullyIdle":false,"terminationReason":"NO_TOOL_CALL"}"#))
        let agyFinish = try #require(decode(.antigravity, #"{"hookEventName":"Stop","conversationId":"agy","fullyIdle":true,"terminationReason":"NO_TOOL_CALL"}"#))
        #expect(decode(.cursor, #"{"hook_event_name":"stop","conversation_id":"cursor","status":"unrecognized"}"#) == nil)

        dashboard.apply(cursorA, at: date)
        dashboard.apply(cursorB, at: date)
        dashboard.apply(aborted, at: date)
        #expect(dashboard.activity(for: .cursor) == .working)
        dashboard.apply(cursorFailed, at: date)
        #expect(dashboard.activity(for: .cursor) == .failed)
        dashboard.apply(agyStart, at: date)
        dashboard.apply(agyBusy, at: date)
        #expect(dashboard.activity(for: .antigravity) == .working)
        dashboard.apply(agyFinish, at: date)
        #expect(dashboard.activity(for: .antigravity) == .done)
    }

    @Test func missingTurnIDOnlyAffectsAnUnambiguousTurn() throws {
        var dashboard = Dashboard(selected: .codex, asOf: date)
        let oldStart = try #require(decode(.codex, #"{"hook_event_name":"UserPromptSubmit","session_id":"shared"}"#))
        let stopA = try #require(decode(.codex, #"{"hook_event_name":"Stop","session_id":"shared","turn_id":"a"}"#))
        let startA = try #require(decode(.codex, #"{"hook_event_name":"UserPromptSubmit","session_id":"shared","turn_id":"a"}"#))
        let startB = try #require(decode(.codex, #"{"hook_event_name":"UserPromptSubmit","session_id":"shared","turn_id":"b"}"#))
        let oldStop = try #require(decode(.codex, #"{"hook_event_name":"Stop","session_id":"shared"}"#))
        let agentStart = try #require(decode(.codex, #"{"hook_event_name":"SubagentStart","session_id":"shared","turn_id":"a","agent_id":"child"}"#))
        let agentStop = try #require(decode(.codex, #"{"hook_event_name":"SubagentStop","session_id":"shared","turn_id":"other","agent_id":"child"}"#))
        dashboard.apply(oldStart, at: date)
        dashboard.apply(stopA, at: date)
        #expect(dashboard.activity(for: .codex) == .done)
        dashboard.apply(startA, at: date)
        dashboard.apply(startB, at: date)
        dashboard.apply(agentStart, at: date)
        dashboard.apply(oldStop, at: date)
        #expect(dashboard.activity(for: .codex) == .working)
        dashboard.apply(stopA, at: date)
        dashboard.apply(oldStop, at: date)
        #expect(dashboard.activity(for: .codex) == .working)
        dashboard.apply(agentStop, at: date)
        #expect(dashboard.activity(for: .codex) == .done)
    }

    @Test func claudePermissionHooksKeepTheBackgroundAgentIdentity() throws {
        var dashboard = Dashboard(selected: .claude, asOf: date)
        let start = try #require(decode(.claude, #"{"hook_event_name":"SubagentStart","session_id":"shared","agent_id":"agent"}"#))
        let wait = try #require(decode(.claude, #"{"hook_event_name":"PermissionRequest","session_id":"shared","agent_id":"agent","prompt_id":"turn"}"#))
        let resume = try #require(decode(.claude, #"{"hook_event_name":"PostToolUse","session_id":"shared","agent_id":"agent","prompt_id":"turn","tool_use_id":"unused"}"#))
        let stop = try #require(decode(.claude, #"{"hook_event_name":"SubagentStop","session_id":"shared","agent_id":"agent","prompt_id":"other"}"#))
        dashboard.apply(start, at: date)
        dashboard.apply(wait, at: date)
        #expect(dashboard.activity(for: .claude) == .waiting)
        dashboard.apply(resume, at: date)
        #expect(dashboard.activity(for: .claude) == .working)
        dashboard.apply(stop, at: date)
        #expect(dashboard.activity(for: .claude) == .done)
    }

    @Test func staleTasksExpireAndRevocationClearsOnlyTheAffectedService() throws {
        var dashboard = Dashboard(selected: .claude, asOf: date)
        let claude = try #require(decode(.claude, #"{"hook_event_name":"UserPromptSubmit","session_id":"gone"}"#))
        let codex = try #require(decode(.codex, #"{"hook_event_name":"UserPromptSubmit","session_id":"active","turn_id":"a"}"#))
        dashboard.apply(claude, at: date)
        dashboard.apply(codex, at: date)
        dashboard.removeTasks(for: .claude)
        #expect(dashboard.activity(for: .claude) == .idle)
        #expect(dashboard.active == [.codex])
        #expect(dashboard.nextTaskExpiry == date.addingTimeInterval(3600))
        dashboard.expireTasks(at: date.addingTimeInterval(3600))
        #expect(dashboard.active.isEmpty)
    }

    @Test func privateSocketEnforcesBothPermissionsAndCanRestartAfterCancellation() throws {
        let endpoint = makeEndpoint()
        defer { try? FileManager.default.removeItem(atPath: endpoint.directory) }
        let permissions = OSAllocatedUnfairLock(initialState: Set<Assistant>())
        let receive = OSAllocatedUnfairLock(initialState: [ActivityEvent]())
        let delivered = DispatchSemaphore(value: 0)
        let permits: @Sendable (Assistant) -> Bool = { service in
            permissions.withLock { $0.contains(service) }
        }
        let handler: @Sendable (ActivityEvent) -> Void = { event in
            receive.withLock { $0.append(event) }
            delivered.signal()
        }
        #expect(ActivityListener(endpoint: endpoint, permits: permits, receive: handler) == nil)
        permissions.withLock { $0 = [.claude, .codex] }
        let listener = try #require(ActivityListener(endpoint: endpoint, permits: permits, receive: handler))
        defer { listener.cancel() }
        #expect(endpoint.validDirectory())
        #expect(endpoint.validSocket())
        #expect(ActivityListener(endpoint: endpoint, permits: permits, receive: handler) == nil)

        let input = #"{"hook_event_name":"UserPromptSubmit","session_id":"session-01","prompt":"synthetic"}"#
        try forward(input, endpoint: endpoint, permits: { _ in false })
        #expect(delivered.wait(timeout: .now() + 0.1) == .timedOut)
        try forward(input, endpoint: endpoint, permits: permits)
        #expect(delivered.wait(timeout: .now() + 1) == .success)
        #expect(receive.withLock { $0.map(\.service) } == [.claude])

        permissions.withLock { $0 = [.codex] }
        try forward(input, endpoint: endpoint, permits: { _ in true })
        #expect(delivered.wait(timeout: .now() + 0.1) == .timedOut)
        listener.cancel()
        #expect(!endpoint.validSocket())

        let reopened = try #require(ActivityListener(endpoint: endpoint, permits: permits, receive: handler))
        defer { reopened.cancel() }
        permissions.withLock { $0 = [.claude] }
        try forward(input, endpoint: endpoint, permits: permits)
        #expect(delivered.wait(timeout: .now() + 1) == .success)
        #expect(receive.withLock { $0.first?.session != $0.last?.session })
    }

    @Test func refusesPermissiveOrSymbolicSocketDirectory() throws {
        let endpoint = makeEndpoint()
        let link = makeEndpoint()
        defer {
            try? FileManager.default.removeItem(atPath: endpoint.directory)
            try? FileManager.default.removeItem(atPath: link.directory)
        }
        #expect(mkdir(endpoint.directory, 0o700) == 0)
        #expect(chmod(endpoint.directory, 0o755) == 0)
        #expect(ActivityListener(endpoint: endpoint, permits: { _ in true }, receive: { _ in }) == nil)
        #expect(chmod(endpoint.directory, 0o700) == 0)
        #expect(symlink(endpoint.directory, link.directory) == 0)
        #expect(ActivityListener(endpoint: link, permits: { _ in true }, receive: { _ in }) == nil)
    }

    @Test func socketDeliversSimultaneousHookCalls() throws {
        let endpoint = makeEndpoint()
        defer { try? FileManager.default.removeItem(atPath: endpoint.directory) }
        let sessions = OSAllocatedUnfairLock(initialState: Set<Data>())
        let delivered = DispatchSemaphore(value: 0)
        let allowsClaude: @Sendable (Assistant) -> Bool = { $0 == .claude }
        let listener = try #require(ActivityListener(endpoint: endpoint, permits: allowsClaude) { event in
            sessions.withLock { _ = $0.insert(event.session) }
            delivered.signal()
        })
        defer { listener.cancel() }
        let count = 8
        DispatchQueue.concurrentPerform(iterations: count) { index in
            let payload = """
                {"hook_event_name":"UserPromptSubmit","session_id":"session-\(index)"}
                """
            try? forward(payload, endpoint: endpoint, permits: allowsClaude)
        }
        let deadline = DispatchTime.now() + 1
        for _ in 0..<count {
            #expect(delivered.wait(timeout: deadline) == .success)
        }
        #expect(sessions.withLock { $0.count } == count)
    }

    @Test func oversizedInputIsRejectedWithoutParsingAPrefix() throws {
        let endpoint = makeEndpoint()
        #expect(mkdir(endpoint.directory, 0o700) == 0)
        defer { try? FileManager.default.removeItem(atPath: endpoint.directory) }
        let url = URL(fileURLWithPath: endpoint.directory + "/fixture")
        let start = Data(#"{"hook_event_name":"UserPromptSubmit","session_id":"session-01"}"#.utf8)
        var data = start
        data.append(Data(repeating: 32, count: ActivityBridge.maximumInputSize - start.count))
        try data.write(to: url)
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        #expect(ActivityBridge.readPayload(from: input.fileDescriptor) == data)

        data.append(32)
        try data.write(to: url)
        try input.seek(toOffset: 0)
        #expect(ActivityBridge.readPayload(from: input.fileDescriptor) == nil)
        #expect(ActivityEvent.decode(data, for: .claude, using: key) == nil)
    }

    private func decode(_ service: Assistant, _ json: String) -> ActivityEvent? {
        ActivityEvent.decode(Data(json.utf8), for: service, using: key)
    }

    private func makeEndpoint() -> ActivityEndpoint {
        ActivityEndpoint(directory: "/private/tmp/glint-activity-" + UUID().uuidString)
    }

    private func forward(_ input: String, endpoint: ActivityEndpoint, permits: (Assistant) -> Bool) throws {
        let pipe = Pipe()
        try pipe.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try pipe.fileHandleForWriting.close()
        ActivityBridge.forward(service: .claude, input: pipe.fileHandleForReading.fileDescriptor,
                               endpoint: endpoint, permits: permits)
    }
}
