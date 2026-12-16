import Foundation
import Testing
@testable import GlintCore

struct DashboardTests {
    let now = Date(timeIntervalSince1970: 1000)

    @Test func onlyTerminalStatesAreTransient() {
        for state in [Activity.working, .waiting, .done, .failed, .idle] {
            #expect(state.isTransient == (state == .done || state == .failed))
        }
    }

    @Test func failedSessionDoesNotMaskActiveWork() {
        var state = Dashboard(selected: .codex, asOf: now)
        state.update(id: "a", assistant: .codex, activity: .failed)
        #expect(state.activity(for: .codex) == .failed)
        state.update(id: "b", assistant: .codex, activity: .working)
        #expect(state.activity(for: .codex) == .working)
    }

    @Test func selectionOnlyChangesDetails() {
        var state = Dashboard(selected: .claude, asOf: now)
        state.update(id: "1", assistant: .codex, activity: .working)
        state.update(id: "2", assistant: .claude, activity: .waiting)
        state.update(id: "3", assistant: .antigravity, activity: .done)
        #expect(state.active == [.claude, .codex])
        state.selected = .antigravity
        #expect(state.active == [.claude, .codex])
        #expect(state.activity(for: .antigravity) == .done)
        #expect(state.activity(for: .grok) == .idle)
    }

    @Test func completingOneSessionPreservesOthers() {
        var state = Dashboard(selected: .codex, asOf: now)
        state.update(id: "a", assistant: .codex, activity: .waiting)
        state.update(id: "b", assistant: .codex, activity: .working)
        state.update(id: "c", assistant: .claude, activity: .working)
        #expect(state.activity(for: .codex) == .waiting)
        state.update(id: "a", assistant: .codex, activity: .done)
        #expect(state.activity(for: .codex) == .working)
        state.update(id: "b", assistant: .codex, activity: .done)
        #expect(state.active == [.claude])
        #expect(state.activity(for: .codex) == .done)
    }
}
