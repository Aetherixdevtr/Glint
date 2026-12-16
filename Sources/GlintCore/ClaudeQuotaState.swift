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
        guard mode.includesCLI, mode != .automatic || desktopChecked,
              let cli, !cli.current(at: now).isEmpty else { return nil }
        return Sample(reading: cli, source: .cli, desktopAccount: nil)
    }
}
