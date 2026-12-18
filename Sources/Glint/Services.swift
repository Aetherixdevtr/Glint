import AppKit
import GlintCore

@MainActor
final class Services: NSObject {
    private let defaults = UserDefaults.standard
    private let worker = DispatchQueue(label: "com.cetinhasan.Glint.limits", qos: .utility, attributes: .concurrent)
    private var quotaSchedules: [Assistant: QuotaSchedule] = [:]
    private var history: [Assistant: LimitHistory] = [:]
    private var lowQuotaHistory: [Assistant: LowQuotaHistory] = [:]
    private var timers: [Assistant: Timer] = [:]
    private var running = false
    private var notificationCheck: Task<Void, Never>?
    private var waitingForNotificationPermission: Set<Assistant> = []
    private var notificationPreferenceChange = UUID()
    private var lowQuotaPreferenceChange = UUID()
    private var notificationSessions: [Assistant: UUID] = [:]
    private var expiredClaudeDesktop: Date?
    private(set) var detected: [Assistant] = []
    private(set) var readings: [Assistant: Reading] = [:]
    private var requests: [Assistant: QuotaRequest] = [:]
    var busy: Dictionary<Assistant, QuotaRequest>.Keys { requests.keys }
    var grokSource: GrokSource? { ServicePrivacy.grokSource() }
    private(set) var grokDesktopAccount: Int?
    var claudeSource: ClaudeSource? { ServicePrivacy.claudeSource() }
    var antigravitySource: AntigravitySource? { ServicePrivacy.antigravitySource() }
    private(set) var antigravityReadingSource: AntigravitySource?
    private var antigravityTask: Task<Void, Never>?
    private var antigravityRelaunch: Task<Void, Never>?
    private var antigravityRunning = false
    private var desktopAccount: Int?
    private(set) var claudeReadingSource: ClaudeSource?
    private var claudeQuota = ClaudeQuotaState()
    private var lastUsageAttempt: Date?
    private var desktopWatcher: ClaudeDesktopCache.Watch?
    private var desktopRefresh: Task<Void, Never>?
    private var desktopCacheChanged = false
    private var claudeListener: DispatchSourceRead?
    private(set) var failed: Set<Assistant> = []
    var changed: (() -> Void)?
    var visibleServices: [Assistant] = [] {
        didSet {
            if visibleQuotaSources != Assistant.groups(for: oldValue) { schedule() }
        }
    }
    var withLimit: Bool {
        get { defaults.bool(forKey: "showLimit") }
        set { defaults.set(newValue, forKey: "showLimit"); schedule(); changed?() }
    }
    var glass: Bool {
        get { defaults.bool(forKey: "glassPanel") }
        set { defaults.set(newValue, forKey: "glassPanel"); changed?() }
    }
    var enabled: [Assistant] { detected.filter { ServicePrivacy.permits($0) } }
    var groups: [Assistant] { Assistant.groups(for: enabled) }

    private var desktop: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: Assistant.codex.bundleID)
    }

    func hasTool(_ source: Assistant) -> Bool {
        !QuotaSource.candidates(source, desktop: desktop).isEmpty
    }

    var alerts: Bool { defaults.bool(forKey: "quotaNotifications") }
    var lowQuotaAlerts: Bool { defaults.bool(forKey: "lowQuotaNotifications") }
    private(set) var access = GlintNotifications.Access.undecided
    var allowed: Bool { access.permitted }
    private var notificationsActive: Bool { alerts && allowed }
    private var visibleQuotaSources: [Assistant] { Assistant.groups(for: visibleServices) }

    func start() {
        running = true
        GlintNotifications.startPresentation()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationDidBecomeActive(_:)),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
        scan()
        checkNotificationAuthorization()
    }

    @objc private func applicationDidBecomeActive(_ notification: Notification) {
        checkNotificationAuthorization()
    }

    func scan() {
        let ws = NSWorkspace.shared
        let previous = groups
        detected = Assistant.allCases.filter { assistant in
            if hasTool(assistant) { return true }
            if ws.urlForApplication(withBundleIdentifier: assistant.bundleID) != nil { return true }
            if assistant == .chatGPT, let combined = ws.urlForApplication(withBundleIdentifier: Assistant.codex.bundleID) {
                return combined.lastPathComponent == "ChatGPT.app"
            }
            return false
        }
        for service in previous where !groups.contains(service) { stop(service) }
        if enabled.contains(.claude), !previous.contains(.claude) { refresh(.claude) }
        let running = !NSRunningApplication.runningApplications(
            withBundleIdentifier: Assistant.antigravity.bundleID).isEmpty
        if enabled.contains(.antigravity), antigravitySource?.order.contains(.desktop) == true,
           running != antigravityRunning || !previous.contains(.antigravity) {
            antigravityRelaunch?.cancel()
            // Give a newly launched app time to publish its local quota service.
            antigravityRelaunch = Task { [weak self] in
                if running && previous.contains(.antigravity) {
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
                guard let self, !Task.isCancelled else { return }
                self.quotaSchedules[.antigravity] = nil
                self.refresh(.antigravity)
            }
        }
        antigravityRunning = running
        schedule()
        changed?()
    }

    func selectGrok(_ source: GrokSource) {
        guard Assistant.grok.members.contains(where: detected.contains) else { return }
        stop(.grok)
        defaults.set(source.rawValue, forKey: ServicePrivacy.grokSourceKey)
        toggle(.grok, on: true)
    }

    func selectAntigravity(_ source: AntigravitySource) {
        guard detected.contains(.antigravity), antigravitySource != source else { return }
        stop(.antigravity)
        defaults.set(source.rawValue, forKey: ServicePrivacy.antigravitySourceKey)
        toggle(.antigravity, on: true)
    }

    private func connectClaude() {
        guard claudeSource?.includesCLI == true, claudeListener == nil else { return }
        claudeListener = ClaudeBridge.listen { [weak self] reading in
            guard let self, let mode = self.claudeSource, mode.includesCLI else { return }
            self.claudeQuota.updateCLI(reading)
            if mode.includesDesktop, !self.claudeQuota.desktopChecked
                || self.claudeQuota.current(for: mode, now: Date())?.source == .desktop { return }
            self.presentClaude()
        }
        if claudeListener == nil, claudeSource == .cli {
            failed.insert(.claude)
            changed?()
        }
    }

    func selectClaude(_ source: ClaudeSource) {
        guard detected.contains(.claude), claudeSource != source else { return }
        stop(.claude)
        defaults.set(source.rawValue, forKey: ServicePrivacy.claudeSourceKey)
        toggle(.claude, on: true)
    }

    private func prepareClaude() -> Bool {
        guard let mode = claudeSource else { return false }
        if mode.includesCLI { connectClaude() }
        if readings[.claude]?.current(at: Date()).isEmpty == true { presentClaude() }
        if mode.includesDesktop { watchClaude() }
        return mode.includesDesktop
    }

    private func watchClaude() {
        guard desktopWatcher == nil else { return }
        desktopWatcher = ClaudeDesktopCache.watch { [weak self] change in
            MainActor.assumeIsolated {
                guard let self, self.desktopRefresh == nil, self.claudeSource?.includesDesktop == true else { return }
                self.desktopRefresh = Task { [weak self] in
                    let delay: Duration = change == .file ? .milliseconds(350) : .seconds(2)
                    do { try await Task.sleep(for: delay) } catch { return }
                    guard let self else { return }
                    self.desktopRefresh = nil
                    guard self.claudeSource?.includesDesktop == true else { return }
                    self.desktopWatcher?.update()
                    if self.busy.contains(.claude) {
                        self.desktopCacheChanged = true
                    } else {
                        self.refresh(.claude, cacheChanged: true)
                    }
                }
            }
        }
    }

    private func finishClaude(_ request: QuotaRequest, mode: ClaudeSource, usage: Reading?) {
        guard requests[.claude] === request else { return }
        guard running, claudeSource == mode, !request.isCancelled else { stop(.claude); return }
        requests[.claude] = nil
        if let usage, mode == .usage { claudeQuota.updateUsage(usage) }
        let now = Date()
        let current = claudeQuota.current(for: mode, now: now)
        quotaSchedules[.claude]?.finish(at: now, succeeded: current?.source == .desktop || (mode == .usage && current != nil))
        let rescan = desktopCacheChanged
        desktopCacheChanged = false
        presentClaude()
        if rescan { refresh(.claude, cacheChanged: true) }
    }

    private func presentClaude() {
        let sample = claudeSource.flatMap { claudeQuota.current(for: $0, now: Date()) }
        if claudeReadingSource != sample?.source || desktopAccount != sample?.desktopAccount {
            history[.claude] = nil
            notificationSessions[.claude] = nil
            readings[.claude] = nil
        }
        claudeReadingSource = sample?.source
        desktopAccount = sample?.desktopAccount
        receive(sample?.reading, service: .claude)
    }

    private func stop(_ service: Assistant) {
        requests.removeValue(forKey: service)?.cancel()
        if service == .grok { grokDesktopAccount = nil }
        if service == .antigravity {
            antigravityTask?.cancel()
            antigravityTask = nil
            antigravityRelaunch?.cancel()
            antigravityRelaunch = nil
            antigravityReadingSource = nil
        }
        if service == .claude {
            expiredClaudeDesktop = nil
            desktopAccount = nil
            claudeReadingSource = nil
            claudeQuota = ClaudeQuotaState()
            desktopWatcher = nil
            desktopRefresh?.cancel()
            desktopRefresh = nil
            desktopCacheChanged = false
            claudeListener?.cancel()
            claudeListener = nil
        }
        readings[service] = nil
        history[service] = nil
        lowQuotaHistory[service] = nil
        quotaSchedules[service] = nil
        timers.removeValue(forKey: service)?.invalidate()
        waitingForNotificationPermission.remove(service)
        notificationSessions[service] = nil
        failed.remove(service)
    }

    func stopAll() {
        running = false
        notificationCheck?.cancel()
        notificationCheck = nil
        NotificationCenter.default.removeObserver(self, name: NSApplication.didBecomeActiveNotification, object: nil)
        for service in Assistant.allCases { stop(service) }
    }

    func toggle(_ service: Assistant, on: Bool) {
        guard !on || service.members.contains(where: detected.contains) else { return }
        for member in service.members {
            defaults.set(on, forKey: ServicePrivacy.key(member))
            if !on { defaults.removeObject(forKey: ServicePrivacy.activityKey(member)) }
        }
        if service == .grok && !on { defaults.removeObject(forKey: ServicePrivacy.grokSourceKey) }
        if service == .claude && !on { defaults.removeObject(forKey: ServicePrivacy.claudeSourceKey) }
        if service == .antigravity && !on { defaults.removeObject(forKey: ServicePrivacy.antigravitySourceKey) }
        if !on { stop(service.quotaSource) }
        changed?()
        if on { refresh(service) }
        schedule()
    }

    // The switch controls Glint's preference only. macOS permission can change independently.
    func setAlerts(_ on: Bool) {
        guard alerts != on else { return }
        notificationPreferenceChange = UUID()
        defaults.set(on, forKey: "quotaNotifications")
        if on { history.removeAll() } else { waitingForNotificationPermission.removeAll() }
        schedule()
        changed?()
        if notificationsActive {
            for service in groups { refresh(service, force: true) }
        }
    }

    func setLowQuotaAlerts(_ on: Bool) {
        guard lowQuotaAlerts != on else { return }
        lowQuotaPreferenceChange = UUID()
        defaults.set(on, forKey: "lowQuotaNotifications")
        changed?()
    }

    func checkNotificationAuthorization() {
        guard running, notificationCheck == nil else { return }
        notificationCheck = Task { [weak self] in
            let status = await GlintNotifications.access()
            guard let self, !Task.isCancelled else { return }
            self.notificationCheck = nil
            self.updateNotificationAuthorization(status)
        }
    }

    private func updateNotificationAuthorization(_ status: GlintNotifications.Access) {
        let previous = access
        access = status
        let waiting = waitingForNotificationPermission
        waitingForNotificationPermission.removeAll()
        for service in waiting where notificationsActive || visibleQuotaSources.contains(service) {
            if permitsQuota(service), quotaDue(service, at: Date()) { refresh(service) }
        }
        schedule()
        if previous != access { changed?() }
    }

    func refresh(_ app: Assistant, force: Bool = false, cacheChanged: Bool = false, manual: Bool = false) {
        let service = app.quotaSource
        guard running, groups.contains(service), ServicePrivacy.permits(service), !busy.contains(service) else { return }
        if service == .claude && !prepareClaude() { return }
        let now = Date()
        let cooldown: TimeInterval = service == .claude ? (force ? 1 : 10) : (force ? 5 : 120)
        guard quotaSchedules[service, default: QuotaSchedule()].begin(at: now, reading: readings[service],
            cooldown: cooldown, sourceChanged: cacheChanged, manual: manual) else { return }
        let request = QuotaRequest()
        requests[service] = request
        schedule()
        changed?()
        if service == .antigravity {
            antigravityTask = Task { [weak self] in
                let result = await QuotaSource.readAntigravity(request)
                guard let self, !Task.isCancelled, self.requests[service] === request else { return }
                self.requests[service] = nil
                self.antigravityTask = nil
                if let source = result?.1, source != self.antigravityReadingSource {
                    // The two local apps can be signed into different Google accounts.
                    self.history[service] = nil
                    self.readings[service] = nil
                    self.notificationSessions[service] = nil
                    self.antigravityReadingSource = source
                }
                self.complete(result?.0, service: service)
            }
            return
        }
        if service == .claude {
            let mode = claudeSource
            worker.async { [weak self] in
                let inspection = ClaudeDesktopCache.inspect(cancelled: { request.isCancelled })
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.requests[service] === request else { return }
                    guard let mode, self.claudeSource == mode, mode.includesDesktop else {
                        self.stop(service)
                        return
                    }
                    let watchChanged = self.desktopWatcher?.update(files: inspection?.files ?? []) == true
                    self.desktopCacheChanged = self.desktopCacheChanged || watchChanged
                    let now = Date()
                    self.claudeQuota.updateDesktop(inspection?.snapshot, now: now)
                    if self.claudeQuota.needsUsage(for: mode, now: now, lastAttempt: self.lastUsageAttempt) {
                        self.lastUsageAttempt = now
                        self.worker.async { [weak self] in
                            let usage = request.readClaudeUsage(candidates: QuotaSource.candidates(.claude))
                            DispatchQueue.main.async { [weak self] in
                                self?.finishClaude(request, mode: mode, usage: usage)
                            }
                        }
                    } else {
                        self.finishClaude(request, mode: mode, usage: nil)
                    }
                }
            }
            return
        }
        if service == .grok {
            let mode = grokSource
            worker.async { [weak self] in
                let sample = QuotaSource.readGrok(request)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.requests[service] === request else { return }
                    self.requests[service] = nil
                    guard self.grokSource == mode, mode != nil else { self.stop(service); return }
                    self.receiveGrok(sample)
                }
            }
            return
        }
        let bundle = desktop
        worker.async { [weak self] in
            let result = QuotaSource.read(service, request: request, desktop: bundle)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.requests[service] === request else { return }
                self.requests[service] = nil
                self.complete(result, service: service)
            }
        }
    }

    private func receiveGrok(_ sample: GrokSample?) {
        switch sample {
        case .ambiguous:
            readings[.grok] = nil
            history[.grok] = nil
            notificationSessions[.grok] = nil
            grokDesktopAccount = nil
        case .desktop(let reading, let account):
            if let old = readings[.grok], old.time > reading.time,
               (grokDesktopAccount == nil || grokDesktopAccount == account),
               !old.lastKnown(at: Date()).isEmpty {
                complete(nil, service: .grok)
                return
            }
            if grokDesktopAccount != account {
                history[.grok] = nil
                notificationSessions[.grok] = nil
            }
            grokDesktopAccount = account
        case .agentHost:
            if grokDesktopAccount != nil {
                history[.grok] = nil
                notificationSessions[.grok] = nil
            }
            grokDesktopAccount = nil
        case nil: break
        }
        complete(sample?.reading, service: .grok)
    }

    private func complete(_ reading: Reading?, service: Assistant) {
        let now = Date()
        let current = reading.map { !$0.current(at: now).isEmpty } ?? false
        quotaSchedules[service]?.finish(at: now, succeeded: current)
        receive(reading, service: service)
    }

    private func receive(_ reading: Reading?, service: Assistant) {
        guard running, groups.contains(service), ServicePrivacy.permits(service) else { return }
        let now = Date()
        let current = reading.map { !$0.current(at: now).isEmpty } ?? false
        let account: Int? = switch service {
        case .grok: grokDesktopAccount
        case .claude: desktopAccount
        default: nil
        }
        if account != nil || lowQuotaHistory[service] != nil {
            lowQuotaHistory[service, default: LowQuotaHistory()].updateAccount(account)
        }
        if let reading { readings[service] = reading }
        if let reading, current {
            failed.remove(service)
            var events = history[service, default: LimitHistory()].observe(reading, at: now,
                                                                           accountConfirmed: account != nil)
            let low = lowQuotaHistory[service]?.observe(reading, at: now,
                                                       enabled: notificationsActive && lowQuotaAlerts) ?? []
            events += low.map { ($0, .lowQuota) }
            notify(service, events, from: reading)
        } else { failed.insert(service) }
        schedule()
        changed?()
    }

    private func schedule() {
        guard running else { return }
        let now = Date()
        for service in Assistant.quotaSources {
            let date = permitsQuota(service) ? nextWake(for: service, at: now) : nil
            if let date, let timer = timers[service],
               timer.fireDate == date || (timer.fireDate <= now && date <= now) { continue }
            timers.removeValue(forKey: service)?.invalidate()
            guard let date else { continue }
            let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] fired in
                let identifier = ObjectIdentifier(fired)
                MainActor.assumeIsolated { self?.wake(service, timerID: identifier) }
            }
            timer.tolerance = min(5, max(0, date.timeIntervalSince(now)) * 0.1)
            RunLoop.main.add(timer, forMode: .common)
            timers[service] = timer
        }
    }

    private func permitsQuota(_ service: Assistant) -> Bool {
        groups.contains(service) && ServicePrivacy.permits(service)
    }

    private func nextWake(for service: Assistant, at now: Date) -> Date? {
        let expiry = service == .claude ? claudeDesktopExpiry : nil
        let reading = readings[service]
        let visible = visibleQuotaSources.contains(service)
        let refresh = visible || notificationsActive ? nextQuotaRefresh(for: service, at: now) : nil
        let boundary = visible ? reading.flatMap { reading in
            (reading.limits.compactMap(\.reset) + [reading.freshUntil, reading.time.addingTimeInterval(900)])
                .filter { $0 > now }.min()
        } : nil
        return [expiry, boundary, refresh].compactMap { $0 }.min()
    }

    private var claudeDesktopExpiry: Date? {
        guard !busy.contains(.claude), claudeSource?.includesCLI == true, claudeReadingSource == .desktop,
              let reading = readings[.claude] else { return nil }
        let resets = reading.limits.compactMap(\.reset)
        let expiry = min(reading.freshUntil, resets.count == reading.limits.count ? resets.max() ?? .distantFuture : .distantFuture)
        return expiry == expiredClaudeDesktop ? nil : expiry
    }

    private func nextQuotaRefresh(for service: Assistant, at now: Date) -> Date? {
        guard !busy.contains(service), !waitingForNotificationPermission.contains(service),
              service != .claude || claudeSource?.includesDesktop == true else { return nil }
        let next = (quotaSchedules[service] ?? QuotaSchedule()).nextRefresh(at: now, reading: readings[service])
        if service == .claude, claudeSource == .usage, claudeReadingSource != .desktop, let lastUsageAttempt {
            return max(next, lastUsageAttempt.addingTimeInterval(300))
        }
        return next
    }

    private func quotaDue(_ service: Assistant, at now: Date) -> Bool {
        nextQuotaRefresh(for: service, at: now).map { $0 <= now } ?? false
    }

    private func wake(_ service: Assistant, timerID: ObjectIdentifier) {
        guard let timer = timers[service], ObjectIdentifier(timer) == timerID else { return }
        timers[service] = nil
        let now = Date()
        if permitsQuota(service) {
            if service == .claude, let expiry = claudeDesktopExpiry, expiry <= now {
                expiredClaudeDesktop = expiry
                refresh(.claude, cacheChanged: true)
            } else if quotaDue(service, at: now) {
                if visibleQuotaSources.contains(service) { refresh(service) }
                else if notificationsActive {
                    waitingForNotificationPermission.insert(service)
                    checkNotificationAuthorization()
                }
            }
        }
        schedule()
        changed?()
    }

    private func notify(_ service: Assistant, _ events: [(Limit, LimitEvent)], from reading: Reading) {
        guard notificationsActive, !events.isEmpty else { return }
        let session = notificationSessions[service] ?? UUID()
        notificationSessions[service] = session
        let preference = notificationPreferenceChange
        let lowPreference = lowQuotaPreferenceChange
        Task { [weak self] in
            let accepted = await GlintNotifications.deliver(service, events: events) { limit, event in
                guard let self, self.notificationsActive, self.notificationPreferenceChange == preference,
                      self.notificationSessions[service] == session, self.permitsQuota(service) else { return false }
                let now = Date()
                guard reading.current(at: now).contains(limit),
                      let latest = self.readings[service]?.current(at: now).first(where: { $0.id == limit.id })
                else { return false }
                if event == .lowQuota {
                    return self.lowQuotaAlerts && self.lowQuotaPreferenceChange == lowPreference &&
                        latest.reset == limit.reset && latest.remaining > 0 &&
                        latest.remaining < Double(LowQuotaHistory.threshold)
                }
                return latest == limit
            }
            if !accepted { self?.checkNotificationAuthorization() }
        }
    }
}
