import Foundation
import CoreFoundation

public struct Limit: Codable, Sendable, Equatable {
    public let id: String
    public let title: String
    public let remaining: Double
    public let reset: Date?

    public var percent: Int {
        remaining == 0 ? 0 : min(100, max(1, Int(remaining.rounded())))
    }

    public func valid(at time: Date) -> Bool {
        (0...100).contains(remaining) && (reset.map { $0 > time } ?? true)
    }
}

public struct Reading: Codable, Sendable {
    public let time: Date
    public let limits: [Limit]

    private let expiresAt: Date?

    init(time: Date, limits: [Limit], expiresAt: Date? = nil) {
        self.time = time
        self.limits = limits
        self.expiresAt = expiresAt
    }

    public var freshUntil: Date { min(expiresAt ?? .distantFuture, time.addingTimeInterval(900)) }

    public func current(at now: Date) -> [Limit] {
        guard now < freshUntil, time <= now.addingTimeInterval(5) else { return [] }
        return limits.filter { $0.valid(at: now) }
    }

    public func compact(at now: Date) -> Int? {
        current(at: now).map(\.percent).min()
    }

    /// Older readings are for the expanded panel only, never alerts or the compact badge.
    public func lastKnown(at now: Date) -> [Limit] {
        guard time <= now.addingTimeInterval(5) else { return [] }
        return limits.filter {
            $0.valid(at: now) && ($0.reset != nil || now.timeIntervalSince(time) < 900)
        }
    }
}

public enum LimitEvent: Equatable, Sendable {
    case exhausted, renewed, lowQuota
}

public struct LimitHistory: Sendable {
    private struct Observation: Sendable {
        let limit: Limit
        let time: Date
        let exhausted: Bool
    }

    private var prior: [String: Observation] = [:]
    public init() {}

    public mutating func observe(_ reading: Reading, at now: Date, accountConfirmed: Bool) -> [(Limit, LimitEvent)] {
        var events: [(Limit, LimitEvent)] = []
        for value in reading.current(at: now) where value.valid(at: reading.time) {
            let old = prior[value.id]
            guard old.map({ $0.time < reading.time }) ?? true else { continue }
            let rolled = old?.limit.reset.map { $0 <= reading.time } == true && value.reset != nil
            var exhausted = rolled ? false : old?.exhausted ?? false
            if value.remaining == 0 {
                if !exhausted { events.append((value, .exhausted)) }
                exhausted = true
            } else if let old {
                if (accountConfirmed && old.limit.remaining == 0) ||
                    (rolled && value.remaining > old.limit.remaining) {
                    events.append((value, .renewed))
                    exhausted = false
                }
            }
            prior[value.id] = Observation(limit: value, time: reading.time, exhausted: exhausted)
        }
        return events
    }
}

public enum LimitParser {
    private typealias Object = [String: Any]

    private static func number(_ raw: Any?) -> Double? {
        guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        return value.doubleValue
    }

    private static func date(_ raw: Any?) -> Date? {
        if let stamp = number(raw) { return Date(timeIntervalSince1970: stamp) }
        guard let raw = raw as? String else { return nil }
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: raw) { return date }
        formatter.formatOptions.insert(.withFractionalSeconds)
        return formatter.date(from: raw)
    }

    private static func antigravityWindow(_ row: Object) -> String? {
        // Desktop encodes the period in bucketId. CLI versions can supply just window.
        for field in ["bucketId", "bucket_id", "id", "window", "displayName"] {
            guard let text = (row[field] as? String)?.lowercased() else { continue }
            let parts = text.split { !$0.isLetter && !$0.isNumber }
            if parts.contains("weekly") || parts.contains("7d") || text == "seven_day" { return "weekly" }
            if parts.contains("5h") || parts.contains("session") || text == "five_hour" { return "5h" }
        }
        return row["window"] is String ? "other" : nil
    }

    private static func antigravityIdentifier(_ row: Object, keys: [String]) -> String? {
        keys.lazy.compactMap { row[$0] as? String }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .first { !$0.isEmpty }
    }

    private static func period(_ key: String) -> String {
        switch key {
        case "weekly", "seven_day", "10080": "Haftalık"
        case "5h", "five_hour", "300": "5 saatlik"
        case "monthly": "Aylık"
        case "daily", "1440": "Günlük"
        default: Int(key) == nil ? "Plan" : key + " dk"
        }
    }

    public static func parse(_ data: Data, for service: Assistant, now: Date = Date()) -> Reading? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? Object else { return nil }
        var limits: [Limit] = []
        func add(_ id: String, _ title: String, _ remaining: Double?, _ raw: Any?) {
            guard let remaining, (0...100).contains(remaining),
                  !limits.contains(where: { $0.id == id }) else { return }
            let reset = date(raw)
            if raw != nil && !(raw is NSNull) && reset == nil { return }
            let value = Limit(id: id, title: title, remaining: remaining, reset: reset)
            if value.valid(at: now) { limits.append(value) }
        }
        switch service {
        case .codex:
            guard let result = root["result"] as? Object,
                  let rates = result["rateLimits"] as? Object else { return nil }
            for key in ["primary", "secondary"] {
                guard let row = rates[key] as? Object, let used = number(row["usedPercent"]) else { continue }
                let minutes = (row["windowDurationMins"] as? Int).map(String.init) ?? ""
                add(key + minutes, period(minutes), 100 - used, row["resetsAt"])
            }
        case .antigravity:
            let command = root["command"] as? Object
            let payload = (root["response"] as? Object) ?? (command?["data"] as? Object) ?? root
            guard root["error"] == nil, let groups = payload["groups"] as? [Object] else { return nil }
            for group in groups {
                let name = antigravityIdentifier(group, keys: ["displayName", "name"]) ?? ""
                let groupID = antigravityIdentifier(group, keys: ["groupId", "group_id", "id"]) ?? name
                let prefix = name.contains("gemini") ? "Gemini" :
                    name.contains("claude") || name.contains("gpt") ? "Claude/GPT" : "Model grubu"
                let buckets = group["buckets"] as? [Object] ?? []
                for key in ["5h", "weekly", "other"] {
                    guard let row = buckets.first(where: { antigravityWindow($0) == key }),
                          let fraction = number(row["remainingFraction"] ?? row["remaining_fraction"]),
                          (0...1).contains(fraction) else { continue }
                    // Keep provider labels out of retained readings. The hash only needs to match within this process.
                    var identity = Hasher()
                    identity.combine(groupID)
                    identity.combine(antigravityIdentifier(row, keys: ["bucketId", "bucket_id", "id"]))
                    add("group-\(identity.finalize())-" + key, prefix + " · " + period(key), fraction * 100,
                        row["resetTime"] ?? row["reset_time"])
                }
            }
        case .grok:
            guard root["status"] as? String == "ok", let used = number(root["usedPercent"]) else { return nil }
            let key = root["period"] as? String ?? "plan"
            add(period(key), period(key), 100 - used, root["resetsAt"])
        case .claude:
            guard let rates = root["rate_limits"] as? Object else { return nil }
            for key in ["five_hour", "seven_day"] {
                guard let row = rates[key] as? Object,
                      let used = number(row["used_percentage"]) else { continue }
                add(key, period(key), 100 - used, row["resets_at"])
            }
        case .chatGPT, .cursor:
            return nil
        }
        return limits.isEmpty ? nil : Reading(time: now, limits: limits)
    }
}
