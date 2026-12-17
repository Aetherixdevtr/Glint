import Foundation

public struct LowQuotaHistory: Sendable {
    public static let threshold = 20

    private struct Period: Hashable, Sendable {
        let account: Int
        let limitID: String
        let reset: Date
    }

    private var account: Int?
    private var previous: Reading?
    private var alerted: Set<Period> = []

    public init() {}

    public mutating func updateAccount(_ account: Int?) {
        guard self.account != account else { return }
        self.account = account
        previous = nil
    }

    public mutating func observe(_ reading: Reading, at now: Date, enabled: Bool) -> [Limit] {
        guard let account, previous.map({ $0.time < reading.time }) ?? true else { return [] }
        let limits = reading.current(at: now).filter { $0.valid(at: reading.time) }
        guard !limits.isEmpty else { return [] }
        alerted = alerted.filter { $0.reset > now }
        defer { previous = reading }
        guard enabled, let previous else { return [] }

        let earlier = previous.current(at: now)
        let threshold = Double(Self.threshold)
        var events: [Limit] = []
        for limit in limits {
            guard let reset = limit.reset, limit.remaining < threshold,
                  earlier.contains(where: { $0.id == limit.id && $0.reset == reset && $0.remaining >= threshold }),
                  alerted.insert(Period(account: account, limitID: limit.id, reset: reset)).inserted else { continue }
            // The exhaustion notification covers a jump directly from above the threshold to zero.
            if limit.remaining > 0 { events.append(limit) }
        }
        return events
    }
}
