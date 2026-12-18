import AppKit
import GlintCore

@MainActor
final class DashboardView: NSView {
    private var metrics: PanelMetrics
    private let tray: ServiceTray
    var resized: (() -> Void)?
    var selectionChanged: (() -> Void)?
    var closing = false {
        didSet {
            if closing { stopTimer() }
            updateMotion()
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        closing ? nil : super.hitTest(point)
    }

    private var isVisible: Bool {
        !closing && window?.occlusionState.contains(.visible) == true && !isHiddenOrHasHiddenAncestor
    }
    private var motion: Bool {
        isVisible
            && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            && !ProcessInfo.processInfo.isLowPowerModeEnabled
    }
    private let services: Services
    let initialGroups: [Assistant]
    private var buttons: [NSButton] = []
    func button(for service: Assistant) -> NSButton? {
        guard let index = initialGroups.firstIndex(of: service.quotaSource) else { return nil }
        return buttons[index]
    }

    private var timer: Timer?
    private(set) var selected: Assistant?
    private var page = 0
    private var bars: [LimitBar] = []
    private var lastRows: [Limit] = []
    private let more = NSButton()
    private let reload = NSButton()
    private let usage = NSButton()
    let options = NSButton()
    override var isFlipped: Bool { true }

    init(selected: Assistant?, services: Services) {
        self.services = services
        self.initialGroups = services.groups
        self.selected = selected?.quotaSource
        let geometry = PanelMetrics(providers: services.groups.count, rows: 1)
        metrics = geometry
        tray = ServiceTray(frame: geometry.tray)
        super.init(frame: NSRect(origin: .zero, size: geometry.size))
        wantsLayer = true
        if geometry.count > 0 { addSubview(tray) }
        for (index, assistant) in services.groups.enumerated() {
            let button = NSButton(image: assistant.brand.icon(size: 30), target: self, action: #selector(select(_:)))
            button.frame = geometry.button(at: index)
            button.isBordered = false
            button.imageScaling = .scaleProportionallyDown
            button.tag = index
            button.toolTip = assistant.groupName
            button.setAccessibilityLabel(assistant.groupName)
            buttons.append(button)
            addSubview(button)
        }
        for (button, name, icon) in [(options, "Ayarlar", "gearshape"),
                                     (reload, "Yenile", "arrow.clockwise"),
                                     (more, "Diğer kotalar", "arrow.right.circle")] {
            button.toolTip = name
            button.isBordered = false
            button.image = NSImage(systemSymbolName: icon, accessibilityDescription: name)
            button.contentTintColor = .white
            button.setAccessibilityLabel(name)
            addSubview(button)
        }
        usage.title = "Kullanımı web’de aç ↗"
        usage.font = .systemFont(ofSize: 12, weight: .medium)
        usage.contentTintColor = .systemTeal
        usage.alignment = .left
        usage.isBordered = false
        usage.target = self
        usage.action = #selector(openUsage)
        addSubview(usage)
        more.target = self
        more.action = #selector(nextPage)
        reload.target = self
        reload.action = #selector(refresh)
        update()
    }

    required init?(coder: NSCoder) { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopTimer()
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        center.removeObserver(self, name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.removeObserver(self, name: .NSSystemClockDidChange, object: nil)
        workspace.removeObserver(self, name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.removeObserver(self, name: NSWorkspace.willSleepNotification, object: nil)
        workspace.removeObserver(self, name: NSWorkspace.didWakeNotification, object: nil)
        guard let window else {
            updateMotion()
            return
        }
        center.addObserver(self, selector: #selector(visibilityChanged),
                           name: NSWindow.didChangeOcclusionStateNotification, object: window)
        center.addObserver(self, selector: #selector(updateMotion), name: .NSProcessInfoPowerStateDidChange, object: nil)
        center.addObserver(self, selector: #selector(refreshCountdown), name: .NSSystemClockDidChange, object: nil)
        workspace.addObserver(self, selector: #selector(updateMotion),
                              name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(willSleep),
                              name: NSWorkspace.willSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(refreshCountdown),
                              name: NSWorkspace.didWakeNotification, object: nil)
        update(force: true)
    }

    override func viewDidHide() {
        super.viewDidHide()
        visibilityChanged()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        visibilityChanged()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func scheduleCountdownTimer(at now: Date, reading: Reading?) {
        let boundary = reading.flatMap { value in
            [value.freshUntil, value.time.addingTimeInterval(900)].filter { $0 > now }.min()
        }
        let countdown = QuotaCountdown.nextUpdate(for: lastRows.compactMap(\.reset), at: now)
        guard isVisible, let next = [boundary, countdown].compactMap({ $0 }).min() else {
            stopTimer()
            return
        }
        if let timer, timer.isValid, abs(timer.fireDate.timeIntervalSince(next)) < 0.01 { return }
        stopTimer()
        let nextTimer = Timer(fire: next, interval: 0, repeats: false) { [weak self] fired in
            let id = ObjectIdentifier(fired)
            MainActor.assumeIsolated { self?.countdownFired(id) }
        }
        nextTimer.tolerance = min(1, max(0, next.timeIntervalSince(now)) * 0.05)
        RunLoop.main.add(nextTimer, forMode: .common)
        timer = nextTimer
    }

    private func countdownFired(_ id: ObjectIdentifier) {
        guard let timer, ObjectIdentifier(timer) == id else { return }
        self.timer = nil
        update()
    }

    @objc private func visibilityChanged() {
        updateMotion()
        if isVisible {
            update()
        } else {
            stopTimer()
        }
    }

    @objc private func willSleep() {
        stopTimer()
    }

    @objc private func refreshCountdown() {
        guard isVisible else {
            stopTimer()
            return
        }
        update(force: true)
    }

    @objc private func updateMotion() {
        for bar in bars { bar.setMotion(motion) }
    }

    @objc private func select(_ sender: NSButton) {
        guard !closing, initialGroups == services.groups, initialGroups.indices.contains(sender.tag) else { return }
        selected = initialGroups[sender.tag]
        selectionChanged?()
        page = 0
        update(force: true)
        if let selected { services.refresh(selected, force: selected == .claude) }
    }

    @objc private func openUsage() {
        if selected == .claude, services.claudeSource?.includesDesktop == true {
            guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Assistant.claude.bundleID) else { return }
            NSWorkspace.shared.openApplication(at: app, configuration: .init())
        } else if let url = selected?.usagePage {
            NSWorkspace.shared.open(url)
        }
        window?.cancelOperation(nil)
    }

    @objc private func refresh() {
        if let selected { services.refresh(selected, force: true, manual: true) }
    }

    @objc private func nextPage() {
        page += 1
        update(force: true)
    }

    func update(force: Bool = false) {
        guard !closing, initialGroups == services.groups else { stopTimer(); return }
        if let selected, !services.groups.contains(selected) { self.selected = services.groups.first }
        for (button, assistant) in zip(buttons, services.groups) {
            button.setAccessibilityValue(assistant == selected ? "Seçili" : "")
            if selected == assistant { tray.select(button.frame, color: assistant.brand.tint, animate: motion) }
        }
        let reading = selected.flatMap { ServicePrivacy.permits($0) ? services.readings[$0] : nil }
        let now = Date()
        let limits = ((selected == .antigravity || selected == .grok) ? reading?.lastKnown(at: now) : reading?.current(at: now)) ?? []
        if page * 2 >= limits.count { page = 0 }
        more.isHidden = limits.count <= 2
        let desktop = selected == .claude && services.claudeSource?.includesDesktop == true
        reload.isEnabled = selected.map { !services.busy.contains($0) && ($0 != .claude || desktop) && ServicePrivacy.permits($0) } ?? false
        usage.title = desktop ? "Claude Desktop’ı aç ↗" : "Kullanımı web’de aç ↗"
        usage.isHidden = !limits.isEmpty || selected?.usagePage == nil || selected.map(services.busy.contains) == true
        usage.toolTip = desktop ? "Claude Desktop’ı aç" : selected?.usagePage?.host
        usage.frame = CGRect(x: metrics.inset, y: 122, width: 190, height: 24)
        let rows = Array(limits.dropFirst(page * 2).prefix(2))
        let next = PanelMetrics(providers: buttons.count, rows: rows.count)
        let changed = metrics.size != next.size
        metrics = next
        if changed { setFrameSize(metrics.size) }
        options.frame = CGRect(x: bounds.width - 60, y: metrics.footer + 8, width: 36, height: 30)
        reload.frame = options.frame.offsetBy(dx: -39, dy: 0)
        more.frame = CGRect(x: bounds.width - 60, y: 60, width: 36, height: 30)
        if changed { resized?() }
        if force || rows != lastRows {
            lastRows = rows
            drawBars()
        }
        scheduleCountdownTimer(at: now, reading: reading)
        needsDisplay = true
    }

    private func drawBars() {
        while bars.count > lastRows.count { bars.removeLast().track.removeFromSuperlayer() }
        guard window != nil, let selected else { return }
        for (index, row) in lastRows.enumerated() {
            if bars.count <= index {
                let bar = LimitBar()
                layer?.addSublayer(bar.track)
                bars.append(bar)
            }
            bars[index].show(row, for: selected, in: metrics.track(at: index), animate: motion)
        }
    }

    private func label(_ string: String, x: CGFloat, y: CGFloat, size: CGFloat,
                       weight: NSFont.Weight = .regular, color: NSColor = .white,
                       trailing: Bool = false, maxWidth: CGFloat? = nil) {
        var attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color
        ]
        let measured = (string as NSString).size(withAttributes: attributes)
        if let maxWidth, ceil(measured.width) > maxWidth {
            let width = max(0, maxWidth)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingTail
            paragraph.alignment = trailing ? .right : .left
            attributes[.paragraphStyle] = paragraph
            let rect = NSRect(x: trailing ? x - width : x, y: y, width: width, height: ceil(measured.height))
            (string as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                                      attributes: attributes)
            return
        }
        (string as NSString).draw(at: NSPoint(x: trailing ? x - measured.width : x, y: y), withAttributes: attributes)
    }

    override func draw(_ dirtyRect: NSRect) {
        let now = Date()
        let muted = NSColor(white: 0.76, alpha: 1)
        let x = metrics.inset, right = bounds.width - x
        guard let selected else {
            label("Etkin servis yok", x: x, y: 12, size: 18, weight: .semibold)
            label("Ayarlar’dan bir servis açabilirsin.", x: x, y: 47, size: 13, color: muted)
            return
        }
        label(selected.groupName, x: x, y: 64, size: 19, weight: .semibold)
        if !more.isHidden {
            label("Grup \(page + 1)", x: right - 35, y: 68, size: 12, color: muted, trailing: true)
        }
        if lastRows.isEmpty {
            let message: String
            if services.busy.contains(selected) { message = "Kota bilgisi alınıyor…" }
            else if !ServicePrivacy.permits(selected) { message = "Servisler’den kota izni ver." }
            else if selected == .claude {
                switch services.claudeSource {
                case .usage: message = "Claude Code girişini ve sürümünü kontrol et."
                case .cli: message = "Claude Code verisi bekleniyor."
                default: message = "Claude’dan güncel kota bekleniyor."
                }
            }
            else if selected == .grok { message = "Grok kullanım verisi alınamadı." }
            else if selected == .antigravity {
                message = services.antigravitySource == .cli
                    ? "Servisler’den Desktop’ı seçebilirsin."
                    : "Antigravity’den kota alınamadı."
            }
            else if selected == .codex { message = "ChatGPT kullanım verisi alınamadı." }
            else { message = "Kota yok. Oturumu kontrol et." }
            label(message, x: x, y: usage.isHidden ? 114 : 101, size: 13, color: muted)
        }
        for (index, quota) in lastRows.enumerated() {
            let y = CGFloat(100 + index * 53)
            let value = "%\(quota.percent) kaldı"
            let valueWidth = ceil((value as NSString).size(withAttributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .semibold)
            ]).width)
            let titleMaxWidth = max(0, metrics.lineWidth - valueWidth - 8)
            let titleWidth = ceil((quota.title as NSString).size(withAttributes: [
                .font: NSFont.systemFont(ofSize: 13, weight: .medium)
            ]).width)
            label(quota.title, x: x, y: y, size: 13, weight: .medium, maxWidth: titleMaxWidth)
            label(value, x: right, y: y, size: 13, weight: .semibold, trailing: true)
            if let reset = quota.reset, let resetText = QuotaCountdown.resetText(for: reset, at: now) {
                let inlineWidth = ceil((resetText as NSString).size(withAttributes: [
                    .font: NSFont.systemFont(ofSize: 11)
                ]).width)
                let inlineSpace = metrics.lineWidth - titleWidth - valueWidth - 16
                if titleWidth <= titleMaxWidth && inlineWidth <= inlineSpace {
                    label(resetText, x: right - valueWidth - 8, y: y + 1, size: 11, color: muted, trailing: true)
                } else {
                    label(resetText, x: x, y: y + 16, size: 10, color: muted, maxWidth: metrics.lineWidth)
                }
            }
        }
        NSColor.white.withAlphaComponent(0.14).setFill()
        CGRect(x: x, y: metrics.footer, width: metrics.lineWidth, height: 1).fill()
        let permitted = ServicePrivacy.permits(selected)
        let reading = permitted ? services.readings[selected] : nil
        var status = "Bekleniyor"
        if !permitted { status = "Kota izni kapalı" }
        else if let reading {
            status = (services.failed.contains(selected) ? "Son alınan " : "Güncellendi ") + reading.time.formatted(date: .omitted, time: .shortened)
        } else if selected == .claude {
            switch services.claudeSource {
            case .automatic: status = "Otomatik · Veri yok"
            case .desktop: status = "Desktop · Veri yok"
            case .usage: status = "Claude Code · /usage"
            default: status = "CLI · Durum satırı"
            }
        }
        else if services.failed.contains(selected) { status = "Veri yok" }
        if selected == .claude, let reading {
            let source = services.claudeReadingSource == .desktop ? "Desktop" : (services.claudeReadingSource == .usage ? "/usage" : "CLI")
            status = lastRows.isEmpty ? "Güncel veri yok" : source + " · " + reading.time.formatted(date: .omitted, time: .shortened)
        }
        if selected == .antigravity || selected == .grok, let reading, !lastRows.isEmpty {
            let desktop = selected == .grok ? services.grokDesktopAccount != nil : services.antigravityReadingSource == .desktop
            let source = desktop ? "Desktop" : "CLI"
            let stale = services.failed.contains(selected) || reading.current(at: now).isEmpty
            let time = Calendar.current.isDateInToday(reading.time)
                ? reading.time.formatted(date: .omitted, time: .shortened)
                : reading.time.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Locale(identifier: "tr_TR")))
            status = (stale ? "Son " : "") + source + " · " + time
        }
        if selected == .grok && lastRows.isEmpty && permitted { status = "Güncel veri yok" }
        if permitted && services.busy.contains(selected) { status = "Yenileniyor…" }
        label(status, x: x, y: metrics.footer + 16, size: 12, color: muted, maxWidth: max(0, reload.frame.minX - x - 6))
        let rowLabels = lastRows.map { quota in
            if let reset = quota.reset, let countdown = QuotaCountdown.text(from: now, to: reset) {
                return "\(quota.title) %\(quota.percent), \(countdown)"
            }
            return "\(quota.title) %\(quota.percent)"
        }
        setAccessibilityLabel(([selected.groupName, status] + rowLabels).joined(separator: ", "))
    }
}
