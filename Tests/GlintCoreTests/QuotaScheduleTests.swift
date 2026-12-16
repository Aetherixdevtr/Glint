import Foundation
@testable import GlintCore
import Testing

struct QuotaScheduleTests {
    let now = Date(timeIntervalSince1970: 2000)

    @Test func pollingDeadlinesStayIndependentAcrossFrequentUpdates() {
        var claude = QuotaSchedule()
        var codex = QuotaSchedule()
        let codexDeadline = now.addingTimeInterval(300)
        let codexStarted = codex.begin(at: now, reading: nil, cooldown: 120)
        #expect(codexStarted)
        codex.finish(at: now, succeeded: true)
        for elapsed in stride(from: 10, through: 290, by: 10) {
            let update = now.addingTimeInterval(Double(elapsed))
            let claudeStarted = claude.begin(at: update, reading: nil, cooldown: 10)
            #expect(claudeStarted)
            claude.finish(at: update, succeeded: true)
            #expect(codex.nextRefresh(at: update, reading: nil) == codexDeadline)
        }
        #expect(codex.nextRefresh(at: codexDeadline, reading: nil) == codexDeadline)
        #expect(claude.nextRefresh(at: codexDeadline, reading: nil) > codexDeadline)
    }

    @Test func manualRetryHonorsCooldownWithoutWaitingForAutomaticBackoff() {
        var schedule = QuotaSchedule()
        _ = schedule.begin(at: now, reading: nil, cooldown: 5)
        schedule.finish(at: now, succeeded: false)
        let spam = schedule.begin(at: now.addingTimeInterval(4), reading: nil, cooldown: 5, manual: true)
        #expect(!spam)
        let retry = now.addingTimeInterval(5)
        let automatic = schedule.begin(at: retry, reading: nil, cooldown: 5)
        #expect(!automatic)
        let manual = schedule.begin(at: retry, reading: nil, cooldown: 5, manual: true)
        #expect(manual)
        schedule.finish(at: retry, succeeded: true)
        #expect(schedule.nextRefresh(at: retry, reading: nil) == retry.addingTimeInterval(300))
    }

    @Test func expiredQuotaGetsOneEarlyRefreshAndIncreasesFailureDelay() {
        var schedule = QuotaSchedule()
        let reset = now.addingTimeInterval(5)
        let reading = Reading(time: now, limits: [Limit(id: "plan", title: "Plan", remaining: 0, reset: reset)])
        let initial = schedule.begin(at: now, reading: nil, cooldown: 120)
        #expect(initial)
        schedule.finish(at: now, succeeded: true)
        #expect(schedule.nextRefresh(at: now, reading: reading) == reset)
        let early = schedule.begin(at: reset, reading: reading, cooldown: 120)
        #expect(early)
        schedule.finish(at: reset, succeeded: false)

        for elapsed in 1..<120 {
            let retried = schedule.begin(at: reset.addingTimeInterval(Double(elapsed)), reading: reading, cooldown: 5)
            #expect(!retried)
        }
        let firstRetry = reset.addingTimeInterval(120)
        #expect(schedule.nextRefresh(at: reset, reading: reading) == firstRetry)
        let retriedFirst = schedule.begin(at: firstRetry, reading: reading, cooldown: 120)
        #expect(retriedFirst)
        schedule.finish(at: firstRetry, succeeded: false)
        let secondRetry = firstRetry.addingTimeInterval(240)
        #expect(schedule.nextRefresh(at: firstRetry, reading: reading) == secondRetry)
        let retriedAgain = schedule.begin(at: secondRetry, reading: reading, cooldown: 120)
        #expect(retriedAgain)
        schedule.finish(at: secondRetry, succeeded: true)
        let retriedAfterSuccess = schedule.begin(at: secondRetry.addingTimeInterval(1), reading: reading, cooldown: 120)
        #expect(!retriedAfterSuccess)
        #expect(schedule.nextRefresh(at: secondRetry, reading: reading) == secondRetry.addingTimeInterval(300))
    }
}
