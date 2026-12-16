import Foundation
import Testing
@testable import GlintCore

struct QuotaProcessTests {
    private func process(_ script: String) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        process.environment = ["PATH": "/bin:/usr/bin"]
        return process
    }

    @Test func localToolUsesExitStatusAndParsedResult() {
        let payload = #"printf '%s' '{"status":"ok","period":"weekly","usedPercent":25}'"#
        let request = QuotaRequest()
        #expect(request.run(process(payload), service: .grok, timeout: 3)?.compact(at: .now) == 75)
        #expect(request.run(process(payload + "; exit 1"), service: .grok, timeout: 3) == nil)
    }

    @Test func deadlineBoundsSilentProcessAndClosedOutput() async throws {
        for command in ["trap '' TERM; exec /bin/sleep 5", "exec 1>&-; exec /bin/sleep 5"] {
            let request = QuotaRequest()
            let child = process(command)
            let start = ContinuousClock.now
            let result = request.run(child, service: .grok, timeout: 0.15)
            #expect(result == nil)
            #expect(!request.isCancelled)
            #expect(start.duration(to: .now) < .seconds(2))
            try await Task.sleep(for: .milliseconds(850))
            #expect(!child.isRunning)
        }
    }

    @Test func revocationStopsPendingAndFutureWork() {
        let request = QuotaRequest()
        let start = ContinuousClock.now
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.1) { request.cancel() }
        #expect(request.run(process("exec /bin/sleep 5"), service: .grok, timeout: 4) == nil)
        #expect(start.duration(to: .now) < .seconds(2))
        let later = process("exit 0")
        #expect(request.run(later, service: .grok, timeout: 1) == nil)
        #expect(later.processIdentifier == 0 || later.processIdentifier == -1)
    }

    @Test func appServerHandshakeReturnsWithoutWaitingForProcessExit() {
        let server = process(#"""
        read -r init
        echo '{"id":1,"result":{}}'
        read -r ready
        read -r query
        echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":41,"windowDurationMins":300}}}}'
        exec /bin/sleep 5
        """#)
        #expect(QuotaRequest().run(server, service: .codex, timeout: 2)?.compact(at: .now) == 59)
    }
}
