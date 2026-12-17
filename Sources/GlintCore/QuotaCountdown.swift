import Foundation

public enum QuotaCountdown: Sendable {
    /// Reject sentinel dates such as `.distantFuture` while allowing up to a leap year.
    public static let maxInterval: TimeInterval = 366 * 86_400

    public static func remainingInterval(from now: Date, to reset: Date) -> TimeInterval? {
        guard now.timeIntervalSinceReferenceDate.isFinite,
              reset.timeIntervalSinceReferenceDate.isFinite else { return nil }
        let remaining = reset.timeIntervalSince(now)
        guard remaining.isFinite, remaining > 0, remaining <= maxInterval else { return nil }
        return remaining
    }

    public static func text(from now: Date, to reset: Date) -> String? {
        guard let remaining = remainingInterval(from: now, to: reset) else { return nil }
        if remaining < 60 { return "<1 dk" }
        let totalMinutes = Int(remaining / 60)
        if totalMinutes < 60 {
            return "\(totalMinutes) dk"
        }
        let totalHours = totalMinutes / 60
        if totalHours < 24 {
            let minutes = totalMinutes % 60
            return minutes == 0 ? "\(totalHours) sa" : "\(totalHours) sa \(minutes) dk"
        }
        let days = totalHours / 24
        let hours = totalHours % 24
        return hours == 0 ? "\(days) gün" : "\(days) gün \(hours) sa"
    }

    public static func resetText(for reset: Date, at now: Date, timeZone: TimeZone = .current) -> String? {
        guard let countdown = text(from: now, to: reset) else { return nil }
        var style = Date.FormatStyle.dateTime
            .day()
            .month(.abbreviated)
            .hour()
            .minute()
            .locale(Locale(identifier: "tr_TR"))
        style.timeZone = timeZone
        return "\(reset.formatted(style)) · \(countdown)"
    }

    public static func nextUpdate(from now: Date, to reset: Date) -> Date? {
        guard let remaining = remainingInterval(from: now, to: reset) else { return nil }
        if remaining < 60 { return reset }
        let totalMinutes = Int(remaining / 60)
        let boundarySeconds = totalMinutes < 24 * 60
            ? totalMinutes * 60
            : (totalMinutes / 60) * 3600
        // Step one second past the threshold so the displayed text has changed when the timer fires.
        return min(reset, reset.addingTimeInterval(-Double(boundarySeconds - 1)))
    }

    public static func nextUpdate(for resets: [Date], at now: Date) -> Date? {
        resets.compactMap { nextUpdate(from: now, to: $0) }.min()
    }
}
