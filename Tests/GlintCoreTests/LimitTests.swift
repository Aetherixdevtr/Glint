import Foundation
@testable import GlintCore
import Testing

struct LimitTests {
    let now = Date(timeIntervalSince1970: 2000)

    @Test func parsesProviderUnitsAndRejectsMissingValues() throws {
        let cases: [(Assistant, String, Int)] = [
            (.codex, #"{"result":{"rateLimits":{"primary":{"usedPercent":24,"resetsAt":3000,"windowDurationMins":300}}}}"#, 76),
            (.claude, #"{"rate_limits":{"five_hour":{"used_percentage":74.2,"resets_at":3000}}}"#, 26),
            (.antigravity, #"{"command":{"data":{"groups":[{"name":"Gemini Models","buckets":[{"window":"5h","remaining_fraction":0.34},{"window":"weekly"}]}]}}}"#, 34),
            (.grok, #"{"status":"ok","period":"weekly","usedPercent":99.99,"resetsAt":"2026-12-23T01:00:00.000Z"}"#, 1)
        ]
        for (service, text, expected) in cases {
            let result = try #require(LimitParser.parse(Data(text.utf8), for: service, now: now))
            #expect(result.compact(at: now) == expected)
            #expect(result.limits.count == 1)
            #expect(result.current(at: now.addingTimeInterval(901)).isEmpty)
            #expect(LimitParser.parse(Data("{}".utf8), for: service) == nil)
        }
    }

    @Test func onlyNotifyOnConfirmedTransitions() {
        func sample(_ percent: Double, _ reset: Double, _ time: Double) -> Reading {
            Reading(time: Date(timeIntervalSince1970: time), limits: [
                Limit(id: "a", title: "5h", remaining: percent, reset: Date(timeIntervalSince1970: reset))
            ])
        }
        var history = LimitHistory()
        func observe(_ reading: Reading) -> [LimitEvent] {
            history.observe(reading, at: reading.time, accountConfirmed: true).map { $0.1 }
        }
        #expect(observe(sample(42, 100, 10)).isEmpty)
        #expect(observe(sample(0, 100, 20)) == [.exhausted])
        #expect(observe(sample(0, 100, 25)).isEmpty)
        #expect(observe(sample(40, 100, 101)).isEmpty)
        #expect(observe(sample(100, 200, 110)) == [.renewed])
        #expect(observe(sample(94, 200, 120)).isEmpty)
        #expect(observe(sample(99, 300, 210)) == [.renewed])
        #expect(observe(sample(99, 300, 215)).isEmpty)
    }

    @Test func unknownAccountRequiresAConfirmedPeriodRollover() {
        let reset = now.addingTimeInterval(60)
        var history = LimitHistory()
        func observe(_ remaining: Double, _ elapsed: TimeInterval, reset: Date?) -> [LimitEvent] {
            let time = now.addingTimeInterval(elapsed)
            let limit = Limit(id: "plan", title: "Plan", remaining: remaining, reset: reset)
            return history.observe(Reading(time: time, limits: [limit]), at: time, accountConfirmed: false).map { $0.1 }
        }
        #expect(observe(0, 0, reset: reset) == [.exhausted])
        #expect(observe(80, 1, reset: reset).isEmpty)
        #expect(observe(0, 2, reset: reset).isEmpty)
        #expect(observe(80, 3, reset: reset.addingTimeInterval(60)).isEmpty)
        #expect(observe(100, 121, reset: reset.addingTimeInterval(120)) == [.renewed])
    }

    @Test func historyOnlyAcceptsRowsCurrentAtDelivery() {
        let delivery = now.addingTimeInterval(30)
        let expired = Limit(id: "ended", title: "Erken", remaining: 0, reset: delivery)
        let valid = Limit(id: "later", title: "Geç", remaining: 0, reset: delivery.addingTimeInterval(30))
        let reading = Reading(time: now, limits: [expired, valid])
        var history = LimitHistory()
        #expect(history.observe(reading, at: delivery, accountConfirmed: true).map { $0.0.id } == [valid.id])

        let newPeriod = Limit(id: expired.id, title: expired.title, remaining: 100, reset: delivery.addingTimeInterval(60))
        let next = Reading(time: delivery, limits: [newPeriod])
        #expect(history.observe(next, at: delivery, accountConfirmed: true).isEmpty)
    }

    @Test func compactUsesSmallestValidQuotaAndNeverGuessesReset() {
        let quotas = [
            Limit(id: "a", title: "A", remaining: 0, reset: now),
            Limit(id: "b", title: "B", remaining: 63, reset: nil),
            Limit(id: "c", title: "C", remaining: 32, reset: now.addingTimeInterval(30))
        ]
        let reading = Reading(time: now, limits: quotas)
        #expect(reading.compact(at: now) == 32)
        #expect(reading.compact(at: now.addingTimeInterval(30)) == 63)
        #expect(reading.compact(at: now.addingTimeInterval(900)) == nil)
    }

    @Test func invalidRatesNeverGenerateFalseAlerts() {
        for input in ["-1", "100.2", "null", "false"] {
            let json = "{\"usedPercent\":\(input),\"status\":\"ok\"}"
            #expect(LimitParser.parse(Data(json.utf8), for: .grok) == nil)
        }
    }
}
