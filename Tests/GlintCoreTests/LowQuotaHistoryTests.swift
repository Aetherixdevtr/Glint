import Foundation
import Testing
@testable import GlintCore

struct LowQuotaHistoryTests {
    private let start = Date(timeIntervalSince1970: 10_000)

    private func reading(_ remaining: Double, at offset: TimeInterval, reset: TimeInterval? = 2_000,
                         id: String = "weekly", expires: TimeInterval? = nil) -> Reading {
        let limit = Limit(id: id, title: id, remaining: remaining, reset: reset.map(start.addingTimeInterval))
        return Reading(time: start.addingTimeInterval(offset), limits: [limit],
                       expiresAt: expires.map(start.addingTimeInterval))
    }

    @Test func firstStrictCrossingAlertsOncePerLimitAndPeriod() {
        var history = LowQuotaHistory()
        history.updateAccount(1)
        func observe(_ sample: Reading) -> [Limit] {
            history.observe(sample, at: sample.time, enabled: true)
        }

        #expect(observe(reading(21, at: 0)).isEmpty)
        #expect(observe(reading(20, at: 1)).isEmpty)
        let crossing = reading(19.9, at: 2)
        #expect(observe(crossing) == crossing.limits)
        #expect(observe(crossing).isEmpty)
        #expect(observe(reading(18, at: 3)).isEmpty)
        #expect(observe(reading(30, at: 4)).isEmpty)
        #expect(observe(reading(15, at: 5)).isEmpty)
        #expect(observe(reading(25, at: 6, id: "session")).isEmpty)
        #expect(observe(reading(15, at: 7, id: "session")).map(\.id) == ["session"])

        #expect(observe(reading(15, at: 2_001, reset: 4_000)).isEmpty)
        #expect(observe(reading(61, at: 2_002, reset: 4_000)).isEmpty)
        #expect(observe(reading(16, at: 2_003, reset: 4_000)).count == 1)
    }

    @Test func changingAccountOrLosingItsIdentityDoesNotBridgeObservations() {
        var history = LowQuotaHistory()
        func observe(_ percent: Double, _ offset: TimeInterval) -> [Limit] {
            let sample = reading(percent, at: offset)
            return history.observe(sample, at: sample.time, enabled: true)
        }

        #expect(observe(35, 0).isEmpty)
        #expect(observe(12, 1).isEmpty)
        history.updateAccount(1)
        #expect(observe(35, 2).isEmpty)
        history.updateAccount(2)
        #expect(observe(12, 3).isEmpty)
        #expect(observe(35, 4).isEmpty)
        #expect(observe(12, 5).count == 1)
        history.updateAccount(nil)
        #expect(observe(35, 6).isEmpty)
        history.updateAccount(1)
        #expect(observe(12, 7).isEmpty)
        #expect(observe(35, 8).isEmpty)
        #expect(observe(12, 9).count == 1)
        history.updateAccount(2)
        #expect(observe(35, 10).isEmpty)
        #expect(observe(12, 11).isEmpty)
    }

    @Test func rejectsStaleReplayedAndUnidentifiedPeriods() {
        var history = LowQuotaHistory()
        history.updateAccount(1)
        func observe(_ sample: Reading, now: Date? = nil) -> [Limit] {
            history.observe(sample, at: now ?? sample.time, enabled: true)
        }

        #expect(observe(reading(40, at: 0, expires: 20)).isEmpty)
        #expect(observe(reading(12, at: 20)).isEmpty)
        #expect(observe(reading(42, at: 21)).isEmpty)
        #expect(observe(reading(12, at: 22, expires: 25), now: start.addingTimeInterval(25)).isEmpty)
        #expect(observe(reading(12, at: 19), now: start.addingTimeInterval(25)).isEmpty)
        #expect(observe(reading(12, at: 26, reset: 2_010)).isEmpty)
        #expect(observe(reading(39, at: 27, reset: nil)).isEmpty)
        #expect(observe(reading(12, at: 28, reset: nil)).isEmpty)
        #expect(observe(reading(42, at: 29)).isEmpty)
        #expect(observe(reading(12, at: 30), now: start.addingTimeInterval(2_000)).isEmpty)
        #expect(observe(reading(12, at: 2_001, reset: 4_000)).isEmpty)
    }

    @Test func turningOnAlertsDoesNotReplayCrossingsAndZeroUsesExhaustion() {
        var history = LowQuotaHistory()
        history.updateAccount(1)
        func observe(_ percent: Double, _ offset: TimeInterval, enabled: Bool = true) -> [Limit] {
            let sample = reading(percent, at: offset)
            return history.observe(sample, at: sample.time, enabled: enabled)
        }

        #expect(observe(42, 0, enabled: false).isEmpty)
        #expect(observe(12, 1, enabled: false).isEmpty)
        #expect(observe(12, 1).isEmpty)
        #expect(observe(12, 2).isEmpty)
        #expect(observe(42, 3).isEmpty)
        #expect(observe(0, 4).isEmpty)
        #expect(observe(42, 5).isEmpty)
        #expect(observe(12, 6).isEmpty)
    }
}
