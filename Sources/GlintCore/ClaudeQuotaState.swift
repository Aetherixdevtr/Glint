import Foundation

public struct ClaudeQuotaState {
    public struct Sample {
        public let reading: Reading
        public let source: ClaudeSource
        public let desktopAccount: Int?
    }

    public private(set) var desktopChecked = false
    private var desktop: Sample?
    private var desktopPending = false
    private var cli: Reading?
    private var usage: Reading?

    public mutating func updateUsage(_ reading: Reading) { usage = reading }

    public func needsUsage(for mode: ClaudeSource, now: Date, lastAttempt: Date?) -> Bool {
        guard mode == .usage, desktopChecked, lastAttempt.map({ now.timeIntervalSince($0) >= 300 }) ?? true else { return false }
        let sample = current(for: mode, now: now)
        return sample == nil || sample?.source == .usage
    }

    public init() {}

    public mutating func updateDesktop(_ snapshot: ClaudeDesktopCache.Snapshot?, now: Date) {
        desktopChecked = true
        desktopPending = snapshot?.reading == nil
        if let snapshot, let reading = snapshot.current(replacing: desktop?.reading, account: desktop?.desktopAccount, now: now) {
            desktop = Sample(reading: reading, source: .desktop, desktopAccount: snapshot.account)
        } else {
            desktop = nil
        }
    }

    public mutating func updateCLI(_ reading: Reading) {
        if cli.map({ $0.time <= reading.time }) ?? true { cli = reading }
    }

    public func current(for mode: ClaudeSource, now: Date) -> Sample? {
        if mode.includesDesktop, let desktop, !desktop.reading.current(at: now).isEmpty,
           mode == .desktop || !desktopPending {
            return desktop
        }
        guard mode.includesCLI, mode == .cli || desktopChecked else { return nil }
        if mode == .usage, let usage, !usage.current(at: now).isEmpty,
           cli.map({ $0.time <= usage.time || $0.current(at: now).isEmpty }) ?? true {
            return Sample(reading: usage, source: .usage, desktopAccount: nil)
        }
        guard let cli, !cli.current(at: now).isEmpty else { return nil }
        return Sample(reading: cli, source: .cli, desktopAccount: nil)
    }
}
