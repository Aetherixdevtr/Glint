import Foundation
import GlintCore
import Testing

struct QuotaCountdownTests {
    let now = Date(timeIntervalSince1970: 1_797_580_800) // 2026-12-18 08:00:00 UTC

    @Test func rejectsInvalidAndExpiredDates() {
        let invalidResets: [Date] = [
            now,
            now.addingTimeInterval(-0.001),
            now.addingTimeInterval(-3600),
            .distantPast,
            .distantFuture,
            now.addingTimeInterval(QuotaCountdown.maxInterval + 1),
            Date(timeIntervalSince1970: .nan),
            Date(timeIntervalSince1970: .infinity),
            Date(timeIntervalSince1970: -.infinity)
        ]

        for reset in invalidResets {
            #expect(QuotaCountdown.remainingInterval(from: now, to: reset) == nil)
            #expect(QuotaCountdown.text(from: now, to: reset) == nil)
            #expect(QuotaCountdown.resetText(for: reset, at: now) == nil)
            #expect(QuotaCountdown.nextUpdate(from: now, to: reset) == nil)
        }

        let validReset = now.addingTimeInterval(300)
        for invalidNow in [
            Date(timeIntervalSince1970: .nan),
            Date(timeIntervalSince1970: .infinity),
            Date(timeIntervalSince1970: -.infinity)
        ] {
            #expect(QuotaCountdown.remainingInterval(from: invalidNow, to: validReset) == nil)
            #expect(QuotaCountdown.text(from: invalidNow, to: validReset) == nil)
            #expect(QuotaCountdown.nextUpdate(from: invalidNow, to: validReset) == nil)
        }
    }

    @Test func formatsTurkishCountdownBoundaries() {
        let cases: [(TimeInterval, String)] = [
            (0.001, "<1 dk"),
            (1, "<1 dk"),
            (59, "<1 dk"),
            (59.999, "<1 dk"),
            (60, "1 dk"),
            (60.5, "1 dk"),
            (119.999, "1 dk"),
            (120, "2 dk"),
            (3_540, "59 dk"),
            (3_599.999, "59 dk"),
            (3_600, "1 sa"),
            (3_659.999, "1 sa"),
            (3_660, "1 sa 1 dk"),
            (7_200, "2 sa"),
            (86_340, "23 sa 59 dk"),
            (86_399.999, "23 sa 59 dk"),
            (86_400, "1 gün"),
            (89_999.999, "1 gün"),
            (90_000, "1 gün 1 sa"),
            (172_800, "2 gün"),
            (604_800, "7 gün"),
            (QuotaCountdown.maxInterval, "366 gün")
        ]

        for (interval, expected) in cases {
            let reset = now.addingTimeInterval(interval)
            #expect(QuotaCountdown.text(from: now, to: reset) == expected)
        }
    }

    @Test func formatsResetDateWithTurkishCountdown() throws {
        let timeZone = try #require(TimeZone(secondsFromGMT: 3 * 3600))
        let reset = now.addingTimeInterval(2 * 3600 + 15 * 60) // 18 Ara 13:15 UTC+3
        let label = try #require(QuotaCountdown.resetText(for: reset, at: now, timeZone: timeZone))
        #expect(label.hasSuffix(" · 2 sa 15 dk"))
        #expect(label.contains("18"))
        #expect(label.contains("13:15"))
    }

    @Test func nextUpdateAdvancesToNextVisibleChange() throws {
        let intervals: [TimeInterval] = [
            0.5, 45, 59.9, 60, 90, 119.9, 120,
            3_599, 3_600, 3_630, 3_660,
            86_399, 86_400, 90_000, 91_000
        ]

        for interval in intervals {
            let reset = now.addingTimeInterval(interval)
            let before = try #require(QuotaCountdown.text(from: now, to: reset))
            let next = try #require(QuotaCountdown.nextUpdate(from: now, to: reset))
            #expect(next > now)
            #expect(next <= reset)
            #expect(QuotaCountdown.text(from: next, to: reset) != before)
        }

        // Under one minute schedules directly at reset so the row clears right on time.
        let soon = now.addingTimeInterval(25)
        #expect(QuotaCountdown.nextUpdate(from: now, to: soon) == soon)
        #expect(QuotaCountdown.text(from: soon, to: soon) == nil)

        // Multi-day countdowns wait until the hour boundary instead of waking every minute.
        let multiDay = now.addingTimeInterval(91_000) // 25 sa 16 dk 40 sn
        let multiDayNext = try #require(QuotaCountdown.nextUpdate(from: now, to: multiDay))
        #expect(multiDayNext.timeIntervalSince(now) == 1_001)
        #expect(QuotaCountdown.text(from: multiDayNext, to: multiDay) == "1 gün")
    }

    @Test func nextUpdateForMultipleResetsAndAfterWake() throws {
        let expired = now.addingTimeInterval(-60)
        let twoDays = now.addingTimeInterval(2 * 86_400 + 1800)
        let tenMinutes = now.addingTimeInterval(630)

        let earliest = QuotaCountdown.nextUpdate(
            for: [expired, .distantFuture, twoDays, tenMinutes],
            at: now
        )
        #expect(earliest == QuotaCountdown.nextUpdate(from: now, to: tenMinutes))
        #expect(QuotaCountdown.nextUpdate(for: [], at: now) == nil)
        #expect(QuotaCountdown.nextUpdate(for: [expired, .distantFuture], at: now) == nil)

        // Simulate waking after 2 hours of sleep.
        let reset = now.addingTimeInterval(3 * 3600 + 30 * 60)
        #expect(QuotaCountdown.text(from: now, to: reset) == "3 sa 30 dk")

        let wakeBeforeReset = now.addingTimeInterval(2 * 3600)
        #expect(QuotaCountdown.text(from: wakeBeforeReset, to: reset) == "1 sa 30 dk")
        let nextAfterWake = try #require(QuotaCountdown.nextUpdate(from: wakeBeforeReset, to: reset))
        #expect(nextAfterWake > wakeBeforeReset)
        #expect(QuotaCountdown.text(from: nextAfterWake, to: reset) == "1 sa 29 dk")

        let wakeAfterReset = now.addingTimeInterval(4 * 3600)
        #expect(QuotaCountdown.text(from: wakeAfterReset, to: reset) == nil)
        #expect(QuotaCountdown.nextUpdate(from: wakeAfterReset, to: reset) == nil)
    }
}
