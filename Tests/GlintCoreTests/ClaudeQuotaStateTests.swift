import Foundation
import Testing
@testable import GlintCore

struct ClaudeQuotaStateTests {
    @Test func automaticChoosesOneCurrentSourceWithoutSharingAccounts() throws {
        let now = Date(timeIntervalSince1970: 1_000)
        let desktop = Reading(time: now, limits: [
            Limit(id: "five_hour", title: "5 saatlik", remaining: 24, reset: now.addingTimeInterval(120))
        ])
        let cli = Reading(time: now, limits: [
            Limit(id: "seven_day", title: "Haftalık", remaining: 85, reset: now.addingTimeInterval(600))
        ])
        let file = URL(fileURLWithPath: "/fixture/0000000000000000_0")
        var state = ClaudeQuotaState()
        state.updateCLI(cli)
        #expect(state.current(for: .automatic, now: now) == nil)
        #expect(state.current(for: .cli, now: now)?.reading.limits == cli.limits)
        #expect(state.current(for: .desktop, now: now) == nil)

        state.updateDesktop(nil, now: now)
        #expect(state.current(for: .automatic, now: now)?.source == .cli)
        state.updateDesktop(.init(reading: desktop, file: file, account: 1), now: now)
        let preferred = try #require(state.current(for: .automatic, now: now))
        #expect(preferred.source == .desktop)
        #expect(preferred.desktopAccount == 1)
        #expect(preferred.reading.limits == desktop.limits)

        let afterReset = now.addingTimeInterval(121)
        #expect(state.current(for: .automatic, now: afterReset)?.source == .cli)
        #expect(state.current(for: .desktop, now: afterReset) == nil)
        #expect(state.current(for: .automatic, now: afterReset)?.desktopAccount == nil)

        state.updateDesktop(.init(reading: nil, file: file, account: 1), now: now)
        #expect(state.current(for: .automatic, now: now)?.source == .cli)
        #expect(state.current(for: .desktop, now: now)?.reading.time == desktop.time)
        state.updateDesktop(.init(reading: nil, file: file, account: 2), now: now)
        #expect(state.current(for: .desktop, now: now) == nil)

        state.updateDesktop(.init(reading: desktop, file: file, account: 2), now: now)
        #expect(state.current(for: .automatic, now: now)?.desktopAccount == 2)
        state.updateDesktop(nil, now: now)
        #expect(state.current(for: .automatic, now: now)?.source == .cli)
        #expect(state.current(for: .automatic, now: now.addingTimeInterval(901)) == nil)
    }
}
