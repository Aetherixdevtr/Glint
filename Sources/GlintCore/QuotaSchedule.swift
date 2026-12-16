import Foundation

public struct QuotaSchedule: Sendable {
    private var lastAttempt: Date?
    private var attemptedReset: Date?
    private var retryAfter: Date?
    private var failures = 0

    public init() {}

    public func nextRefresh(at now: Date, reading: Reading?) -> Date {
        if let retryAfter { return retryAfter }
        let regular = lastAttempt?.addingTimeInterval(300) ?? now
        let reset = unattemptedResets(in: reading).min()
        return min(regular, reset ?? regular)
    }

    public mutating func begin(at now: Date, reading: Reading?, cooldown: TimeInterval,
                               sourceChanged: Bool = false, manual: Bool = false) -> Bool {
        // A direct user retry may bypass automatic backoff, but not the short cooldown.
        guard manual || sourceChanged || (retryAfter.map { $0 <= now } ?? true) else { return false }
        let reset = unattemptedResets(in: reading).filter { $0 <= now }.max()
        let cooled = lastAttempt.map { now.timeIntervalSince($0) >= cooldown } ?? true
        guard sourceChanged || reset != nil || cooled else {
            return false
        }
        if let reset { attemptedReset = reset }
        lastAttempt = now
        retryAfter = nil
        return true
    }

    public mutating func finish(at now: Date, succeeded: Bool) {
        if succeeded {
            failures = 0
            retryAfter = nil
            return
        }
        failures = min(failures + 1, 4)
        retryAfter = now.addingTimeInterval(Double(120 << (failures - 1)))
    }

    private func unattemptedResets(in reading: Reading?) -> [Date] {
        reading?.limits.compactMap(\.reset).filter { reset in
            attemptedReset.map { reset > $0 } ?? true
        } ?? []
    }
}
