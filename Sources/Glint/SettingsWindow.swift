import AppKit
import GlintCore
import GlintUpdates

@MainActor
final class SettingsWindow: NSWindow, NSWindowDelegate {
    private let updates: UpdateController
    private let services: Services
    private let canvas = PanelBackground()
    private weak var today: PanelToday?
    private weak var quickJump: SettingsButton?
    private let preview = NotchButton(frame: CGRect(x: 0, y: 0, width: 192, height: 34))
    private var section: PanelSection = .today
    private var sample: Assistant = .chatGPT
    private weak var effectMenu: NSPopUpButton?
    private var serviceButtons: [SettingsButton] = []
    private let accent = PanelTheme.accent
    private let muted = PanelTheme.secondary
    private let surface = PanelTheme.control
    private var permissionNote = ""
    private var previewEvent = LimitEvent.renewed
    private let previewEvents: [LimitEvent] = [.exhausted, .renewed, .lowQuota]
    private weak var previewMessage: NSTextField?
    var taskStatus: ((Assistant) -> (received: Bool, activity: Activity)?)?
    private var taskButtons: [Assistant: SettingsButton] = [:]
    private var taskDots: [Assistant: PanelCanvas] = [:]
    private var checks: [Assistant: QuotaRequest] = [:]
    private var setups: [Assistant: ActivitySetup] = [:]
    private var taskApps: [Assistant: URL] = [:]
    private var taskLabels: [Assistant: NSTextField] = [:]
    var onActivityChange: (() -> Void)?
    private var lastAccess = GlintNotifications.Access.undecided
    private var requestingPermission = false
    private var sendingTest = false
    private var testAfterGrant = false
    private let taskProviders: [Assistant] = [.codex, .claude, .cursor, .antigravity]
    var onContent: (() -> Void)?
    var onEffect: ((NotchEffect) -> Void)?
    var onClose: (() -> Void)?

    init(services: Services, updates: UpdateController) {
        self.updates = updates
        self.services = services
        let size = PanelTheme.size
        let screen = NSScreen.main?.visibleFrame.size ?? size
        let scale = min(1, screen.width / size.width, screen.height / size.height)
        super.init(contentRect: CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale),
                   styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        updates.changed = { [weak self] in
            if self?.section == .updates { self?.reload() }
        }
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        title = "Glint"
        isMovableByWindowBackground = true
        appearance = NSAppearance(named: .darkAqua)
        titlebarSeparatorStyle = .none
        isOpaque = true
        backgroundColor = PanelTheme.background
        contentView = canvas
        canvas.bounds.size = size
        delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(preview, selector: #selector(NotchButton.updateMotion),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(preview, selector: #selector(NotchButton.updateMotion),
            name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(checkConnections),
            name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(updateToday),
            name: .NSCalendarDayChanged, object: nil)
        center()
        reload()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "k", attachedSheet == nil {
            showQuickJump()
            return true
        }
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { performClose(nil) }

    func windowWillClose(_ notification: Notification) {
        cancelChecks()
        today?.stop()
        onClose?()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) {
        preview.updateMotion()
        updateToday()
    }

    @objc func updateToday() { today?.update() }

    private func button(_ parent: NSView, _ title: String, _ symbol: String,
                        _ frame: CGRect, _ action: Selector, tag: Int = 0) -> SettingsButton {
        let b = SettingsButton(title: title, target: self, action: action)
        b.frame = frame
        b.tag = tag
        b.isBordered = false
        b.font = .systemFont(ofSize: 12, weight: .medium)
        b.contentTintColor = muted
        b.wantsLayer = true
        b.layer?.cornerRadius = 6
        b.layer?.cornerCurve = .continuous
        if !symbol.isEmpty {
            b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .medium))
            b.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            b.imageHugsTitle = true
        }
        b.setAccessibilityLabel(title)
        parent.addSubview(b)
        return b
    }

    @discardableResult
    private func headerAction(_ page: PanelCanvas, _ title: String, _ symbol: String, _ action: Selector) -> SettingsButton {
        let b = button(page, title, symbol, .zero, action)
        let width = ceil(b.intrinsicContentSize.width) + 20
        b.frame = CGRect(x: page.bounds.width - width, y: 0, width: width, height: 26)
        b.fill = surface
        b.contentTintColor = .white
        return b
    }

    func reload() {
        today?.stop()
        today = nil
        canvas.subviews.forEach { $0.removeFromSuperview() }
        preview.removeFromSuperview()
        preview.updateMotion()
        preview.effects.removeFromSuperview()
        serviceButtons.removeAll()
        cancelChecks()
        taskApps.removeAll()
        taskButtons.removeAll()
        taskLabels.removeAll()
        taskDots.removeAll()

        let navigation = PanelNavigation(target: self, action: #selector(changeTab(_:)))
        navigation.draw(on: canvas, selected: section)
        quickJump = button(canvas, "Hızlı geçiş   ⌘ K", "magnifyingglass",
                           CGRect(x: 798, y: 27, width: 138, height: 29), #selector(showQuickJump))
        quickJump?.fill = PanelTheme.surface
        quickJump?.layer?.cornerRadius = 14
        quickJump?.layer?.borderColor = PanelTheme.line.cgColor
        quickJump?.layer?.borderWidth = 1
        quickJump?.identifier = .init("panel.jump")
        let settings = button(canvas, "", "slider.horizontal.3", CGRect(x: 950, y: 26, width: 34, height: 30),
                              #selector(changeTab(_:)), tag: PanelSection.appearance.rawValue)
        settings.image = PanelTheme.icon("slider.horizontal.3", size: 17)
        settings.toolTip = "Çentik görünümü"
        settings.setAccessibilityLabel(settings.toolTip)
        let quit = button(canvas, "", "power", CGRect(x: 136, y: 561, width: 29, height: 30), #selector(quitApp))
        quit.toolTip = "Glint’ten çık · " + updates.version
        quit.setAccessibilityLabel("Glint’ten çık")

        if section == .today {
            let view = PanelToday(services: services, navigation: navigation)
            // The date shares the header. Keep both navigation controls above that transparent area.
            canvas.addSubview(view, positioned: .below, relativeTo: quickJump)
            today = view
            view.update()
            return
        }

        let x = PanelTheme.contentX + PanelTheme.inset
        let page = canvas.box(x, 132, canvas.bounds.width - x - 18 - PanelTheme.inset, 474, color: .clear, radius: 0)
        page.text(section.heading, 0, 0, 21, .semibold)
        switch section {
        case .today: break
        case .appearance: appearancePage(page)
        case .services: servicePage(page)
        case .notifications: notificationPage(page)
        case .tasks: tasksPage(page)
        case .updates: updatesPage(page)
        }
    }

    @objc private func showQuickJump() {
        guard let quickJump else { return }
        let menu = NSMenu()
        for destination in PanelSection.allCases {
            let item = menu.addItem(withTitle: destination.heading, action: #selector(changeTab(_:)), keyEquivalent: "")
            item.target = self
            item.tag = destination.rawValue
            item.image = PanelTheme.icon(destination.symbol, size: 14)
            item.state = destination == section ? .on : .off
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: quickJump.bounds.height + 4), in: quickJump)
    }

    private func updatesPage(_ page: PanelCanvas) {
        page.text("Glint " + updates.version + " · " + updates.channel, 0, 34, 13, .regular, muted)
        let canCheck = updates.canCheck
        let check = headerAction(page, "Güncellemeleri denetle", "arrow.clockwise", #selector(checkUpdates))
        check.isEnabled = canCheck && !updates.busy && !updates.installed
        page.rule(65)
        page.text("Her gün otomatik denetle", 0, 84, 13, .semibold)
        page.text("GitHub’a bağlanır. Kurulum yalnızca sen onayladığında başlar.", 0, 107, 12, .regular, muted)
        addSwitch(page, y: 86, on: updates.automaticChecks, action: #selector(changeUpdateChecks(_:)),
                  name: "Her gün otomatik denetle", enabled: canCheck)
        page.rule(143)
        let statusText = canCheck ? updates.status : "Bu geliştirme sürümü için güncelleme denetimi kapalı."
        let status = NSTextField(wrappingLabelWithString: statusText)
        status.font = .systemFont(ofSize: 13, weight: .medium)
        status.textColor = .white
        status.isSelectable = false
        status.maximumNumberOfLines = 3
        status.lineBreakMode = .byWordWrapping
        status.frame = CGRect(x: 0, y: 166, width: page.bounds.width, height: 62)
        page.addSubview(status)
        if updates.busy {
            let indicator = NSProgressIndicator(frame: CGRect(x: 0, y: 232, width: page.bounds.width, height: 10))
            indicator.style = .bar
            indicator.isIndeterminate = true
            indicator.startAnimation(nil)
            page.addSubview(indicator)
        } else if updates.notes != nil && !updates.installed {
            let notes = button(page, "Sürüm notları", "arrow.up.right",
                               CGRect(x: 0, y: 233, width: 130, height: 30), #selector(showRelease))
            notes.contentTintColor = accent
            if updates.canInstall {
                let install = button(page, "Güncelle", "arrow.down.circle",
                                     CGRect(x: page.bounds.width - 125, y: 233, width: 125, height: 30), #selector(confirmUpdate))
                install.fill = surface
                install.contentTintColor = .white
            }
        }
    }

    @objc private func changeUpdateChecks(_ sender: NSSwitch) { updates.automaticChecks = sender.state == .on }
    @objc private func checkUpdates() { updates.check() }
    @objc private func showRelease() {
        if let url = updates.notes { NSWorkspace.shared.open(url) }
    }

    @objc private func confirmUpdate() {
        let alert = NSAlert()
        alert.messageText = "Glint güncellensin mi?"
        alert.informativeText = updates.usesHomebrew
            ? "Homebrew yalnızca Glint’i derleyip güncelleyecek. Kurulum doğrulanınca Glint yeniden açılacak. Bu sırada uygulamayı açık tut."
            : updates.channel + " üzerinden yeni sürüm indirilip kurulacak. Bu işlem birkaç dakika sürebilir. İşlem bitene kadar Glint’i açık tut."
        alert.addButton(withTitle: "Şimdi güncelle")
        alert.addButton(withTitle: "Daha sonra")
        alert.beginSheetModal(for: self) { [weak self] result in
            if result == .alertFirstButtonReturn { self?.updates.install() }
        }
    }

    private let rowHeight: CGFloat = 72

    private func providerList(_ page: PanelCanvas, count: Int) -> PanelCanvas {
        let list = page.box(0, 63, page.bounds.width, rowHeight * CGFloat(count) + 1, color: .clear, radius: 0)
        for index in 0...count { list.rule(CGFloat(index) * rowHeight) }
        return list
    }

    private func provider(_ service: Assistant, name: String, in list: PanelCanvas, y: CGFloat) {
        let icon = NSImageView(image: service.icon(size: 36))
        icon.frame = CGRect(x: 0, y: y + 14, width: 36, height: 36)
        icon.setAccessibilityElement(false)
        list.addSubview(icon)
        list.text(name, 50, y + 23, 14, .semibold)
    }

    private func appearancePage(_ page: PanelCanvas) {
        let sky = SettingsLandscape(frame: CGRect(x: 0, y: 47, width: page.bounds.width, height: 146))
        sky.wantsLayer = true
        sky.layer?.cornerRadius = 12
        sky.layer?.masksToBounds = true
        page.addSubview(sky)
        preview.isBordered = false
        preview.title = ""
        preview.setAccessibilityLabel("Çentik önizlemesi")
        preview.setFrameOrigin(CGPoint(x: sky.bounds.midX - preview.bounds.midX, y: 0))
        sky.addSubview(preview.effects)
        sky.addSubview(preview)
        let dockWidth = CGFloat(Assistant.brands.count * 34 + 6)
        let dock = PanelCanvas(frame: CGRect(x: (sky.bounds.width - dockWidth) / 2, y: 98, width: dockWidth, height: 34))
        dock.wantsLayer = true
        dock.layer?.cornerRadius = 10
        dock.layer?.backgroundColor = PanelTheme.background.cgColor
        sky.addSubview(dock)
        for (i, assistant) in Assistant.brands.enumerated() {
            let b = button(dock, "", "", CGRect(x: 4 + 34 * i, y: 3, width: 32, height: 28),
                           #selector(changeSample(_:)), tag: i)
            b.image = assistant.icon(size: 22)
            b.imagePosition = .imageOnly
            b.toolTip = assistant.rawValue
            b.setAccessibilityLabel(assistant.rawValue)
            serviceButtons.append(b)
        }
        page.text("Çentik efekti", 0, 223, 13, .medium)
        page.text("Üstteki logolardan birini seçerek rengi dene.", 0, 244, 12, .regular, muted)
        let menu = NSPopUpButton(frame: CGRect(x: page.bounds.width - 213, y: 228, width: 151, height: 26))
        menu.addItems(withTitles: NotchEffect.allCases.map(\.title))
        menu.font = .systemFont(ofSize: 12)
        menu.isBordered = false
        menu.wantsLayer = true
        menu.layer?.cornerRadius = 6
        menu.layer?.backgroundColor = surface.cgColor
        menu.target = self
        menu.action = #selector(changeEffect(_:))
        menu.setAccessibilityLabel("Çentik efekti")
        page.addSubview(menu)
        effectMenu = menu
        for step in [-1, 1] {
            let previous = step == -1
            let b = button(page, "", previous ? "chevron.left" : "chevron.right",
                           CGRect(x: page.bounds.width - (previous ? 56 : 26), y: 228, width: 26, height: 26),
                           #selector(stepEffect(_:)), tag: step)
            b.fill = surface
            b.toolTip = previous ? "Önceki efekt" : "Sonraki efekt"
            b.setAccessibilityLabel(b.toolTip)
        }
        page.rule(278)
        page.text("Çentik içeriği", 0, 298, 13, .medium)
        page.text("Önizlemedeki yüzde örnektir.", 0, 319, 12, .regular, muted)
        let mode = NSSegmentedControl(labels: ["Yalnızca logo", "Logo ve limit"], trackingMode: .selectOne,
                                      target: self, action: #selector(changeContent(_:)))
        mode.controlSize = .small
        mode.selectedSegment = services.withLimit ? 1 : 0
        mode.frame = CGRect(x: page.bounds.width - 200, y: 304, width: 200, height: 26)
        mode.toolTip = "En düşük kalan kota gösterilir."
        mode.setAccessibilityLabel("Çentik içeriği")
        page.addSubview(mode)
        page.rule(351)
        page.text("Liquid Glass", 0, 370, 13, .medium)
        page.text("Çentiğe tıklayınca açılan kota paneline cam efekti uygula.", 0, 391, 12, .regular, muted)
        addSwitch(page, y: 377, on: services.glass, action: #selector(changeGlass(_:)), name: "Çentik panelinde Liquid Glass")
        updatePreview()
    }

    private func updatePreview() {
        let effect = NotchEffect.load()
        effectMenu?.selectItem(withTitle: effect.title)
        for (i, button) in serviceButtons.enumerated() {
            let chosen = Assistant.brands[i] == sample
            button.fill = chosen ? surface.highlight(withLevel: 0.12) ?? surface : .clear
            button.setAccessibilityValue(chosen ? "Seçili" : "")
        }
        preview.effect = effect
        preview.present(sample, percentage: 72, withLimit: services.withLimit)
        preview.needsLayout = true
        preview.updateMotion()
    }

    private func addSwitch(_ parent: PanelCanvas, y: CGFloat, on: Bool, action: Selector, name: String,
                           tag: Int = 0, enabled: Bool = true) {
        let control = NSSwitch()
        control.controlSize = .small
        control.sizeToFit()
        control.setFrameOrigin(CGPoint(x: parent.bounds.width - control.frame.width, y: y + (24 - control.frame.height) / 2))
        control.state = on ? .on : .off
        control.tag = tag
        control.target = self
        control.action = action
        control.isEnabled = enabled
        control.setAccessibilityLabel(name)
        parent.addSubview(control)
    }

    func showServices() {
        testAfterGrant = false
        permissionNote = ""
        section = .services
        reload()
    }

    private func servicePage(_ page: PanelCanvas) {
        headerAction(page, "Yeniden tara", "arrow.clockwise", #selector(scan))
        page.text("Kotasını takip etmek istediğin servisleri seç.", 0, 32, 12, .regular, muted)
        let list = providerList(page, count: Assistant.quotaSources.count)
        for (i, service) in Assistant.quotaSources.enumerated() {
            let y = CGFloat(i) * rowHeight + 4
            provider(service.brand, name: service.groupName, in: list, y: y)
            let detected = service.members.contains(where: services.detected.contains)
            let granted = service.members.contains { ServicePrivacy.permits($0) }
            let detail: String
            if !detected { detail = granted ? "Bulunamadı · İzni kapatabilirsin" : "Bu Mac’te bulunamadı" }
            else if !granted { detail = "Bağlı değil" }
            else if !ServicePrivacy.permits(service) { detail = "Kota izni kapalı" }
            else if service == .claude {
                switch services.claudeSource {
                case .automatic: detail = "Otomatik · Desktop ve Claude Code"
                case .desktop: detail = "Desktop · Yerel kota kaydı"
                case .cli: detail = "CLI · Claude Code durum satırı"
                case .usage: detail = "Desktop + Claude Code /usage"
                case nil: detail = "Kaynak seç"
                }
            } else if service == .grok {
                switch services.grokSource {
                case .automatic: detail = "Otomatik · Önce CLI, sonra Desktop"
                case .desktop: detail = "Desktop · Grok Bot haftalık kotası"
                case .agentHost: detail = "Yalnızca CLI · agent-host"
                case nil: detail = "Kaynak seç"
                }
            } else if service == .antigravity {
                switch services.antigravitySource {
                case .automatic: detail = "Otomatik · Önce Desktop, sonra CLI"
                case .desktop: detail = "Yalnızca Desktop"
                case .cli: detail = "Yalnızca CLI · Desktop izni kapalı"
                case nil: detail = "Kaynak seç"
                }
            } else if !services.hasTool(service) { detail = "Yerel kota aracı bulunamadı" }
            else { detail = "Kota takibi açık" }
            list.text(detail, 213, y + 24, 12, .regular, muted)
            if let url = service.usagePage {
                let web = button(list, "Kullanım", "arrow.up.right", CGRect(x: list.bounds.width - 223, y: y + 18, width: 82, height: 27),
                                 #selector(openUsage(_:)), tag: i)
                web.imagePosition = .imageTrailing
                web.toolTip = url.absoluteString
                web.setAccessibilityLabel(service.groupName + " kullanım sayfasını aç")
            }
            let hasSources = service == .claude || service == .antigravity || service == .grok
            if detected && granted && (hasSources || !ServicePrivacy.permits(service)) {
                let help = button(list, hasSources ? "Kaynak" : "Kota izni", "chevron.down",
                                  CGRect(x: list.bounds.width - 134, y: y + 19, width: 79, height: 25), #selector(requestQuota(_:)), tag: i)
                help.fill = surface
                help.imagePosition = .imageTrailing
            }
            if detected || granted {
                addSwitch(list, y: y + 20, on: granted, action: #selector(toggleService(_:)),
                          name: service.groupName, tag: i)
            }
        }
        let info = page.box(0, list.frame.maxY + 17, page.bounds.width, 94, color: PanelTheme.surface, radius: 14)
        let status = button(info, "Claude Code bağlantısı", "terminal",
                            CGRect(x: info.bounds.width - 187, y: 10, width: 173, height: 26), #selector(claudeSetup))
        status.contentTintColor = accent
        info.symbol("lock.shield", in: CGRect(x: 14, y: 12, width: 22, height: 22), size: 15, color: accent)
        info.text("Hesap ve erişim", 44, 15, 13, .semibold)
        info.text("Kota bağlı hesaba aittir. Masaüstünde farklı bir hesap açık olabilir. Glint tarayıcı verilerini okumaz.", 44, 39, 12, .regular, muted)
        info.text("Erişimi kapattığında sorgular durur ve kota verileri bellekten silinir.", 44, 59, 12, .regular, muted)
    }

    func updatePermissions() {
        guard section == .notifications, lastAccess != services.access else { return }
        if testAfterGrant && services.allowed {
            testAfterGrant = false
            sendTestNotification()
            return
        }
        if !sendingTest { permissionNote = "" }
        reload()
    }

    private func notificationPage(_ page: PanelCanvas) {
        let access = services.access
        lastAccess = access
        page.text("Kota değişiklikleri için macOS bildirimleri al.", 0, 32, 12, .regular, muted)
        let test = headerAction(page, sendingTest ? "Gönderiliyor…" : "Test gönder",
                                "paperplane", #selector(sendTestNotification))
        test.isEnabled = !sendingTest && !requestingPermission
        test.setAccessibilityLabel("Test bildirimi gönder")
        page.rule(63)
        page.symbol("bell.badge", in: CGRect(x: 0, y: 83, width: 24, height: 24), size: 15, color: accent)
        page.text("Kota bildirimleri", 36, 77, 13, .medium)
        let detail = services.alerts && !services.allowed
            ? "Bildirimler macOS izni verilince başlayacak."
            : "Bağlı tüm servisler için geçerli."
        page.text(detail, 36, 98, 12, .regular, muted)
        addSwitch(page, y: 83, on: services.alerts, action: #selector(toggleAlerts(_:)), name: "Kota bildirimleri")
        page.rule(127)
        page.symbol("gauge.with.dots.needle.33percent", in: CGRect(x: 0, y: 143, width: 24, height: 24),
                    size: 15, color: accent)
        page.text("Düşük kota uyarısı", 36, 136, 13, .medium)
        let lowDetail = "Kota %\(LowQuotaHistory.threshold)’nin altına düşünce uyarır. Claude Desktop ve Grok Desktop."
        page.text(lowDetail, 36, 157, 12, .regular, muted)
        addSwitch(page, y: 143, on: services.lowQuotaAlerts, action: #selector(toggleLowQuotaAlerts(_:)),
                  name: "Düşük kota uyarısı", enabled: services.alerts)
        page.rule(182)
        page.symbol("lock.shield", in: CGRect(x: 0, y: 194, width: 24, height: 24), size: 15, color: muted)
        page.text("macOS bildirim izni", 36, 198, 13, .medium)
        let request = access == .undecided || access == .unavailable
        let title = switch access {
        case .undecided: requestingPermission ? "Bekleniyor…" : "İzin ver"
        case .unavailable: "Tekrar kontrol et"
        case .denied: "Ayarları aç"
        case .quiet: "Sessiz"
        case .allowed: "İzin verildi"
        }
        let permission = button(page, title, request ? "arrow.up.circle" : "chevron.right",
                                CGRect(x: page.bounds.width - 137, y: 194, width: 137, height: 25),
                                request ? #selector(requestNotificationAccess) : #selector(openNotifications))
        permission.imagePosition = .imageTrailing
        permission.alignment = .right
        permission.contentTintColor = access == .allowed ? NSColor.systemMint : accent
        permission.toolTip = access.description
        permission.isEnabled = !requestingPermission && !sendingTest
        page.rule(231)
        page.text("Önizleme", 0, 250, 13, .semibold)
        let events = NSSegmentedControl(labels: ["Limit doldu", "Kota yenilendi", "Düşük kota"], trackingMode: .selectOne,
                                        target: self, action: #selector(changePreviewEvent(_:)))
        events.controlSize = .small
        events.selectedSegment = previewEvents.firstIndex(of: previewEvent) ?? 0
        events.frame = CGRect(x: page.bounds.width - 300, y: 245, width: 300, height: 26)
        events.setAccessibilityLabel("Bildirim örneği")
        page.addSubview(events)
        let scene = NotificationPreview(frame: CGRect(x: 0, y: 278, width: page.bounds.width, height: 93))
        scene.wantsLayer = true
        scene.layer?.cornerRadius = 12
        scene.layer?.cornerCurve = .continuous
        scene.layer?.masksToBounds = true
        page.addSubview(scene)
        let overlay = PanelCanvas(frame: scene.bounds)
        scene.addSubview(overlay)
        let banner = overlay.box(overlay.bounds.midX - 185, 12, 370, 68, color: surface, radius: 15)
        let icon = NSImageView(frame: CGRect(x: 10, y: 12, width: 44, height: 44))
        icon.image = NSApp.applicationIconImage
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        banner.addSubview(icon)
        banner.text(sample.groupName + " · Haftalık", 61, 15, 13, .semibold)
        banner.text("şimdi", 322, 16, 11, .regular, muted)
        previewMessage = banner.text(GlintNotifications.message(previewEvent, percent: 100), 61, 36, 12)
        let note = permissionNote.isEmpty ? "Glint açıkken kotalar yaklaşık 5 dakikada bir kontrol edilir." : permissionNote
        let color = permissionNote.isEmpty ? muted : accent
        page.symbol("info.circle", in: CGRect(x: 0, y: 388, width: 16, height: 20), size: 12, color: color)
        page.text(note, 21, 390, 12, .regular, color)
    }

    @objc private func changePreviewEvent(_ sender: NSSegmentedControl) {
        guard previewEvents.indices.contains(sender.selectedSegment) else { return }
        previewEvent = previewEvents[sender.selectedSegment]
        previewMessage?.stringValue = GlintNotifications.message(previewEvent, percent: 100)
        previewMessage?.sizeToFit()
    }

    private func chooseGrokSource(then next: (() -> Void)? = nil) {
        let sheet = NSAlert()
        sheet.messageText = "Grok kotası nereden alınsın?"
        sheet.informativeText = """
        Glint, Grok ve Cursor’ı ön planda algılar. Otomatik mod önce imzalı agent-host aracını dener. Araç mevcut oturumla sağlayıcıya bağlanabilir.

        Kota alınamazsa Glint, Grok Bot’un bu Mac’teki haftalık kota kaydını okur. Giriş ekranı açmaz, çerezleri ve sohbetleri okumaz.

        Hesaplar ve Cursor kotası farklı olabilir. Panelde kaynağı ve ölçüm zamanını görebilirsin.
        """
        sheet.addButton(withTitle: "Otomatik")
        sheet.addButton(withTitle: "Yalnızca CLI")
        sheet.addButton(withTitle: "Yalnızca Desktop")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self else { return }
            let mode: GrokSource
            switch response {
            case .alertFirstButtonReturn: mode = .automatic
            case .alertSecondButtonReturn: mode = .agentHost
            case .alertThirdButtonReturn: mode = .desktop
            default: return
            }
            if services.grokSource != mode { services.selectGrok(mode) }
            reload()
            next?()
        }
    }

    private func chooseAntigravitySource(then next: (() -> Void)? = nil) {
        let sheet = NSAlert()
        sheet.messageText = "Antigravity kotası nereden alınsın?"
        sheet.informativeText = """
        Desktop açıkken Glint, Google imzalı yerel servisten kota özetini ister. Bağlantı bilgisi yalnızca bu Mac’te kullanılır. CLI kurulumu gerekmez.

        Otomatik modda Desktop yanıt vermezse kurulu ve imzalı agy aracı kullanılır. Bu araç Google’a bağlanabilir ve farklı bir hesap açık olabilir.

        İki kaynak da kapalıysa panelde son ölçüm, zamanı ile gösterilir. Yenilenme bildirimi için güncel veri gerekir.
        """
        sheet.addButton(withTitle: "Otomatik")
        sheet.addButton(withTitle: "Yalnızca Desktop")
        sheet.addButton(withTitle: "Yalnızca CLI")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self else { return }
            let mode: AntigravitySource
            switch response {
            case .alertFirstButtonReturn: mode = .automatic
            case .alertSecondButtonReturn: mode = .desktop
            case .alertThirdButtonReturn: mode = .cli
            default: return
            }
            services.selectAntigravity(mode)
            reload()
            next?()
        }
    }

    private func chooseClaudeSource(then next: (() -> Void)? = nil) {
        let sheet = NSAlert()
        sheet.messageText = "Claude kotası nereden alınsın?"
        sheet.informativeText = """
        Otomatik mod önce Claude Desktop’ın güncel yerel kota kaydını kullanır. Bulamazsa Claude Code’un durum satırından gelen kotayı gösterir. Kaynakların hesapları farklı olabilir.

        Desktop deneysel. Çerez veya Anahtar Zinciri gerekmez. Hesap değiştiğinde önceki kayıt 15 dakika görünebilir.

        Desktop + /usage, yerel veri güncel değilse izninle çevrimiçi sorgu yapar. Durum satırı bağlantısı gerekmez.
        """
        sheet.addButton(withTitle: "Otomatik")
        sheet.addButton(withTitle: "Yalnızca Desktop")
        sheet.addButton(withTitle: "Yalnızca Claude Code")
        sheet.addButton(withTitle: "Desktop + /usage…")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self else { return }
            let source: ClaudeSource
            switch response {
            case .alertFirstButtonReturn: source = .automatic
            case .alertSecondButtonReturn: source = .desktop
            case .alertThirdButtonReturn: source = .cli
            case NSApplication.ModalResponse(rawValue: 1003):
                let consent = NSAlert()
                consent.messageText = "Claude Code ile çevrimiçi kota sorgulansın mı?"
                consent.informativeText = """
                Desktop kaydı ve durum satırı güncel değilse Glint, imzalı Claude Code (2.1 serisi, en az 2.1.340) ile en sık 5 dakikada bir /usage çalıştırır. Claude Code, açık oturumunla Anthropic’e bağlanır. Desktop hesabın farklı olabilir.

                Glint yalnızca kalan hakları ve yenilenme zamanlarını işler. Kapatmak için başka bir kaynak seç veya kota takibini kapat.
                """
                consent.addButton(withTitle: "İzin ver")
                consent.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
                consent.beginSheetModal(for: self) { [weak self] result in
                    guard let self, result == .alertFirstButtonReturn else { return }
                    self.services.selectClaude(.usage)
                    self.reload()
                    next?()
                }
                return
            default: return
            }
            if services.claudeSource != source { services.selectClaude(source) }
            reload()
            if let next { next() } else if source.includesCLI { claudeSetup() }
        }
    }

    @objc private func claudeSetup() {
        let sheet = NSAlert()
        sheet.messageText = "Claude Code kota bağlantısı"
        sheet.informativeText = """
        Glint, ~/.claude/settings.json dosyasına bir durum satırı komutu ekleyebilir. Başka bir durum satırının üzerine yazmaz. Komuta proje ve oturum bilgileri de gelebilir. Glint yalnızca kota yüzdelerini ve yenilenme zamanlarını iletir.

        Bu işlem Claude Code kullanıcı ayarını günceller. Zaten bağlıysan bu adımı atlayabilirsin. Claude Code’u güvenilen bir klasörde yeniden başlat.
        """
        sheet.addButton(withTitle: "Bağla").isEnabled = services.claudeSource?.includesCLI == true
        sheet.addButton(withTitle: "Bağlantıyı kaldır")
        sheet.addButton(withTitle: "Komutu kopyala")
        sheet.addButton(withTitle: "Şimdi değil").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self else { return }
            if response == .alertThirdButtonReturn, let path = ProviderConnection.hookExecutable?.path {
                let command = "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "' --claude-status"
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(command, forType: .string)
                return
            }
            guard response == .alertFirstButtonReturn || response == .alertSecondButtonReturn else { return }
            changeConnection(.claudeStatus, enabled: response == .alertFirstButtonReturn)
        }
    }

    private func cancelChecks() {
        for request in checks.values { request.cancel() }
        checks.removeAll()
        setups.removeAll()
    }

    // Recheck when returning from provider settings. No timer or resident app-server.
    @objc private func checkConnections() { runChecks(approveCodex: false) }

    private func runChecks(approveCodex: Bool) {
        guard section == .tasks, !taskLabels.isEmpty else { return }
        for service in taskProviders where services.enabled.contains(service) && ServicePrivacy.permitsActivity(service) {
            guard checks[service] == nil else { continue }
            let request = QuotaRequest()
            checks[service] = request
            setups[service] = .checking
            let desktop = NSWorkspace.shared.urlForApplication(withBundleIdentifier: service.bundleID)
            taskApps[service] = desktop
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let candidates = service == .codex ? QuotaSource.candidates(.codex, desktop: desktop) : []
                let state = ActivitySetup.check(service, request: request, candidates: candidates,
                                                approveReviewedCodexHooks: approveCodex && service == .codex)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.checks[service] === request else { return }
                    self.checks[service] = nil
                    self.setups[service] = state
                    self.updateTaskLabels()
                    if service == .codex, approveCodex {
                        if case .approval = state, self.attachedSheet == nil, self.isKeyWindow,
                           ServicePrivacy.permitsActivity(.codex) { self.reviewCodex() }
                    }
                }
            }
        }
        updateTaskLabels()
    }

    func updateTaskLabels() {
        for (service, label) in taskLabels {
            guard let action = taskButtons[service] else { continue }
            let detected = services.detected.contains(service)
            let enabled = services.enabled.contains(service)
            let status = taskStatus?(service)
            let setup = setups[service] ?? .checking
            var title = "Bağla"
            var launchesApp = false
            var dot = NSColor(white: 0.44, alpha: 1)
            action.isEnabled = true
            if !enabled || !ServicePrivacy.permitsActivity(service) {
                checks.removeValue(forKey: service)?.cancel()
                setups[service] = nil
                if !detected {
                    label.stringValue = "Bu Mac’te bulunamadı"
                    title = "Yeniden tara"
                } else {
                    label.stringValue = enabled ? "Görev takibi kapalı" : service.groupName + " izni gerekiyor"
                }
            } else if let status {
                label.stringValue = setup.label(for: service, received: status.received, activity: status.activity)
                dot = .systemOrange
                switch setup == .unknown && status.received ? .ready : setup {
                case .checking:
                    title = "Kontrol…"
                    dot = muted
                    action.isEnabled = false
                case .approval: title = "Toplu onay"
                case .disabled, .unknown: title = "Onayı incele"
                case .unnamed: title = "Adı güncelle"
                case .missing, .unreadable: title = "Onar"
                case .ready:
                    launchesApp = !status.received && taskApps[service] != nil
                    title = launchesApp ? "Aç" : "Yönet"
                    dot = status.received ? .systemMint : accent
                }
            } else {
                label.stringValue = "Yerel bağlantı kurulamadı"
                title = "Tekrar dene"
                dot = .systemOrange
            }
            taskDots[service]?.layer?.backgroundColor = dot.cgColor
            label.toolTip = label.stringValue
            guard action.title != title else { continue }
            action.title = title
            action.image = launchesApp ? NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 10, weight: .medium)) : nil
            action.imagePosition = launchesApp ? .imageTrailing : .noImage
            action.imageHugsTitle = true
            let width = max(60, ceil(action.intrinsicContentSize.width) + 20)
            action.frame = CGRect(x: action.frame.maxX - width, y: action.frame.minY, width: width, height: 25)
            action.toolTip = launchesApp ? service.rawValue + " uygulamasını aç" : nil
            action.setAccessibilityLabel(action.toolTip ?? service.rawValue + " · " + title)
            action.fill = title == "Bağla" ? PanelTheme.selection : surface
            action.contentTintColor = title == "Bağla" ? accent : .white
        }
    }

    private func tasksPage(_ page: PanelCanvas) {
        page.text("Arka plandaki görevleri ve izin isteklerini çentikte gör.", 0, 32, 12, .regular, muted)
        headerAction(page, "Kontrol et", "arrow.clockwise", #selector(checkConnections))
        let list = providerList(page, count: taskProviders.count)
        for (i, service) in taskProviders.enumerated() {
            let y = CGFloat(i) * rowHeight + 4
            let name = service == .claude ? "Claude Code" : service.rawValue
            provider(service, name: name, in: list, y: y)
            taskDots[service] = list.box(213, y + 29, 6, 6, color: muted, radius: 3)
            let label = list.text("", 225, y + 24, 12, .regular, muted)
            label.frame = CGRect(x: 225, y: y + 24, width: list.bounds.width - 400, height: 18)
            label.lineBreakMode = .byTruncatingTail
            taskLabels[service] = label
            taskButtons[service] = button(list, "", "", CGRect(x: list.bounds.width - 99, y: y + 19, width: 60, height: 25),
                                          #selector(taskAction(_:)), tag: i)
            let more = button(list, "", "ellipsis", CGRect(x: list.bounds.width - 28, y: y + 18, width: 28, height: 27),
                              #selector(manageTasks(_:)), tag: i)
            more.setAccessibilityLabel(name + " bağlantı seçenekleri")
            more.toolTip = "Bağlantı bilgileri ve kaldırma"
        }
        checkConnections()
        let privacy = page.box(0, list.frame.maxY + 17, page.bounds.width, 94, color: PanelTheme.surface, radius: 14)
        privacy.symbol("lock.shield", in: CGRect(x: 12, y: 12, width: 22, height: 22), size: 15, color: accent)
        privacy.text("Gizlilik", 43, 14, 13, .semibold)
        privacy.text("Glint ekranını okumaz. Mesajları, yanıtları ve araç çıktılarını kaydetmez.", 43, 35, 12, .regular, muted)
        privacy.text("Görev durumu yalnızca bellekte, izinler ve bağlantı ayarları bu Mac’te kalır.", 43, 53, 12, .regular, muted)
    }

    @objc private func taskAction(_ sender: NSButton) {
        let service = taskProviders[sender.tag]
        guard services.detected.contains(service) else { scan(); return }
        guard services.enabled.contains(service) else {
            requestConnection(service.quotaSource) { [weak self] in self?.confirmTask(service) }
            return
        }
        guard ServicePrivacy.permitsActivity(service) else { confirmTask(service); return }
        guard let status = taskStatus?(service) else { onActivityChange?(); checkConnections(); return }
        switch setups[service] {
        case .ready where !status.received && taskApps[service] != nil:
            guard let app = taskApps[service] else { return }
            NSWorkspace.shared.openApplication(at: app, configuration: .init()) { [weak self] _, error in
                guard error != nil else { return }
                DispatchQueue.main.async { [weak self] in self?.scan() }
            }
        case .missing, .unreadable, .unnamed, .approval: confirmTask(service)
        case .unknown where status.received: manageTasks(sender)
        case .disabled, .unknown: reviewCodex()
        default: manageTasks(sender)
        }
    }

    private func confirmTask(_ service: Assistant) {
        guard services.enabled.contains(service) else { return }
        let connection = ProviderConnection.activity(service)
        let sheet = NSAlert()
        let name = service == .claude ? "Claude Code" : service.rawValue
        sheet.messageText = name + " görevleri çentikte görünsün mü?"
        var detail = "Glint bu Mac’te ~/\(connection.path) dosyasına görev komutlarını ekler. Mevcut komutlar korunur. Dosyanın biçimi değişebilir."
        if service == .codex {
            guard let command = try? connection.activityCommand() else { return }
            detail += """

            Codex’in şu sekiz olayı için yalnızca aşağıdaki komuta izin verirsin. Codex yeni kayıtların onayını kendi ayarlarına kaydeder.

            UserPromptSubmit, PermissionRequest, PostToolUse, Stop, Interrupt, SessionEnd, SubagentStart, SubagentStop

            \(command)
            """
        } else if service == .antigravity {
            detail += "\n\nAntigravity’de glint-activity grubu etkinleşir. Yeni görevle birlikte başlar. Ayrı bir onay listesi gerekmez."
        }
        sheet.informativeText = detail + "\n\n\(name) mesaj ve araç çıktısı gönderebilir. Glint bunları kaydetmez veya paylaşmaz. Görev durumu ve geçici kimlik özetleri bellekte kalır."
        sheet.addButton(withTitle: service == .codex ? "Bağla ve izin ver" : "Bağla")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.changeConnection(connection, enabled: true) }
        }
    }

    private func reviewCodex() {
        let sheet = NSAlert()
        sheet.messageText = "Glint komutlarını Codex’te incele"
        let desktop = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Assistant.codex.bundleID)
        let instructions = desktop == nil ? "Codex’in komut satırında /hooks menüsünü aç." :
            "Ayarlar’da Hooks bölümünü seç veya yeni sohbette Review hooks düğmesini kullan."
        let command = (try? ProviderConnection.activity(.codex).activityCommand()) ?? "--glint-activity Codex"
        sheet.informativeText = """
        \(instructions) Olay listesi açılırsa önce Stop satırını seç. İçinde Glint’i bul ve komutu karşılaştır.

        Yalnızca şu komutla eşleşen Glint kayıtlarını onayla.

        \(command)

        Glint’e döndüğünde onayların kontrol edilir. İlk görev geldiğinde “Bağlandı” yazar.
        """
        sheet.addButton(withTitle: desktop == nil ? "Tamam" : "Ayarları aç")
        if desktop != nil { sheet.addButton(withTitle: "Şimdi değil").keyEquivalent = "\u{1b}" }
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard response == .alertFirstButtonReturn, let desktop,
                  let url = URL(string: "codex://settings/hooks") else { return }
            NSWorkspace.shared.open([url], withApplicationAt: desktop, configuration: .init()) { _, error in
                guard error != nil else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    let warning = NSAlert()
                    warning.messageText = "Codex ayarları açılamadı"
                    warning.informativeText = "Codex’te Ayarlar → Hooks bölümünü aç. Komut satırını kullanıyorsan /hooks yaz."
                    warning.beginSheetModal(for: self)
                }
            }
        }
    }

    @objc private func manageTasks(_ sender: NSButton) {
        let service = taskProviders[sender.tag]
        let name = service == .claude ? "Claude Code" : service.rawValue
        let connection = ProviderConnection.activity(service)
        let sheet = NSAlert()
        sheet.messageText = name + " görev bağlantısı"
        let hint = service == .antigravity
            ? "Glint, glint-activity grubuna PreInvocation ve Stop olaylarını ekler. Antigravity’de yeni bir görev başlat. Açık bir oturumda gerekirse uygulamayı yeniden başlat."
            : name + " içinde yeni bir görev başlat. Durum değişmezse uygulamayı yeniden başlat."
        sheet.informativeText = """
        \(hint) İlk görev sinyali geldiğinde Glint bağlantıyı doğrular.

        Bağlantıyı kaldırırsan görev takibi durur ve ~/\(connection.path) içinden yalnızca bu kurulumun görev komutları silinir. Kota ayarın korunur.
        """
        sheet.addButton(withTitle: "Tamam")
        sheet.addButton(withTitle: "Bağlantıyı kaldır").hasDestructiveAction = true
        if service == .codex && ServicePrivacy.permitsActivity(.codex) {
            sheet.addButton(withTitle: "Onayı incele")
        }
        sheet.beginSheetModal(for: self) { [weak self] response in
            if response == .alertSecondButtonReturn { self?.changeConnection(connection, enabled: false) }
            if response == .alertThirdButtonReturn { self?.reviewCodex() }
        }
    }

    private func changeConnection(_ connection: ProviderConnection, enabled: Bool) {
        if case let .activity(service) = connection {
            guard !enabled || services.enabled.contains(service) else { return }
            if !enabled {
                UserDefaults.standard.removeObject(forKey: ServicePrivacy.activityKey(service))
                onActivityChange?()
            }
        }
        let result = NSAlert()
        do {
            try connection.apply(enabled: enabled)
            if case let .activity(service) = connection, enabled {
                UserDefaults.standard.set(true, forKey: ServicePrivacy.activityKey(service))
                onActivityChange?()
            }
            if case .activity(let service) = connection {
                if enabled && service == .codex {
                    checks.removeValue(forKey: .codex)?.cancel()
                    runChecks(approveCodex: true)
                } else { reload() }
                return
            }
            result.messageText = enabled ? "Bağlantı ayarlandı" : "Glint komutu kaldırıldı"
            result.informativeText = enabled
                ? "Yeni görevlerde etkin olması için Claude Code’u yeniden başlatman gerekebilir."
                : "Açık oturumlar eski ayarları kullanmaya devam ederse uygulamayı yeniden başlat."
        } catch {
            result.messageText = "Ayar dosyası değiştirilmedi"
            result.informativeText = connection == .claudeStatus
                ? "Mevcut durum satırı veya dosya izinleri nedeniyle işlem yapılamadı. Kendi durum satırını kullanıyorsan Glint’e ayrıca kota iletebilirsin."
                : "Dosya biçimini, izinleri ve mevcut komutları kontrol et. Glint yalnızca kendi komutlarını yönetir."
        }
        reload()
        result.beginSheetModal(for: self)
    }

    @objc private func changeTab(_ sender: Any) {
        guard let tag = (sender as? NSButton)?.tag ?? (sender as? NSMenuItem)?.tag,
              let destination = PanelSection(rawValue: tag) else { return }
        if destination != .notifications { testAfterGrant = false; permissionNote = "" }
        section = destination
        if section == .notifications { services.checkNotificationAuthorization() }
        reload()
    }

    @objc private func changeSample(_ sender: NSButton) { sample = Assistant.brands[sender.tag]; updatePreview() }
    @objc private func stepEffect(_ sender: NSButton) {
        guard let menu = effectMenu, menu.numberOfItems > 0 else { return }
        menu.selectItem(at: (menu.indexOfSelectedItem + sender.tag + menu.numberOfItems) % menu.numberOfItems)
        changeEffect(menu)
    }

    @objc private func changeEffect(_ sender: NSPopUpButton) {
        guard NotchEffect.allCases.indices.contains(sender.indexOfSelectedItem) else { return }
        let value = NotchEffect.allCases[sender.indexOfSelectedItem]
        value.save()
        onEffect?(value)
        updatePreview()
    }
    @objc private func changeContent(_ sender: NSSegmentedControl) {
        services.withLimit = sender.selectedSegment == 1
        onContent?()
        updatePreview()
    }
    @objc private func changeGlass(_ sender: NSSwitch) { services.glass = sender.state == .on }
    @objc private func toggleService(_ sender: NSSwitch) {
        let service = Assistant.quotaSources[sender.tag]
        guard sender.state == .on else {
            services.toggle(service, on: false)
            reload()
            return
        }
        sender.state = .off
        requestConnection(service)
    }

    @objc private func openUsage(_ sender: NSButton) {
        guard let url = Assistant.quotaSources[sender.tag].usagePage else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func requestQuota(_ sender: NSButton) {
        requestConnection(Assistant.quotaSources[sender.tag])
    }

    private func requestConnection(_ service: Assistant, then next: (() -> Void)? = nil) {
        if service == .claude { chooseClaudeSource(then: next); return }
        if service == .antigravity { chooseAntigravitySource(then: next); return }
        if service == .grok { chooseGrokSource(then: next); return }
        let sheet = NSAlert()
        sheet.messageText = service.groupName + " bağlantısına izin verilsin mi?"
        let scope: String
        switch service {
        case .codex:
            scope = "Glint, ChatGPT ve Codex uygulamalarını ön planda algılar. \(service.rawValue) aracının açık hesabındaki kotayı tek satırda gösterir. Araç sağlayıcıya bağlanabilir. Ortak kullanım plana bağlıdır."
        default:
            scope = "Glint ön plandaki uygulamayı algılar ve imzalı komut satırı aracıyla kalan kullanım hakkını sorgular. Araç, bu Mac’teki oturumla sağlayıcıya bağlanabilir."
        }
        sheet.informativeText = scope + "\n\nGlint sohbet kaydetmez. Kota bilgisi bellekte tutulur. Bu izni Servisler’den geri alabilirsin."
        sheet.addButton(withTitle: "İzin Ver")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            services.toggle(service, on: true)
            reload()
            next?()
        }
    }
    @objc private func openNotifications() {
        let pane = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        for address in [pane + "?id=" + ServicePrivacy.appDomain, pane] {
            if let url = URL(string: address), NSWorkspace.shared.open(url) { return }
        }
        permissionNote = "Sistem Ayarları → Bildirimler → Glint → Bildirimlere izin ver"
        reload()
    }

    private func explainBlockedTest() {
        guard section == .notifications, attachedSheet == nil else { return }
        let sheet = NSAlert()
        sheet.messageText = "Glint bildirimlerine izin ver"
        sheet.informativeText = """
        Açılan Glint sayfasında “Bildirimlere izin ver” anahtarını aç. Bu sekmeye döndüğünde bir test bildirimi gönderilecek.
        """
        sheet.addButton(withTitle: "Sistem Ayarları’nı aç")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.testAfterGrant = true
            self.permissionNote = "İzin verip buraya döndüğünde bir test bildirimi gönderilecek."
            self.reload()
            self.openNotifications()
        }
    }

    @objc private func requestNotificationAccess() {
        guard !requestingPermission, !sendingTest else { return }
        guard services.access == .undecided else {
            services.checkNotificationAuthorization()
            return
        }
        requestingPermission = true
        reload()
        Task { [weak self] in
            let status = await GlintNotifications.access(request: true)
            guard let self else { return }
            requestingPermission = false
            services.checkNotificationAuthorization()
            guard section == .notifications else { return }
            permissionNote = status == .unavailable ? status.description : ""
            reload()
        }
    }

    @objc private func sendTestNotification() {
        guard !sendingTest, !requestingPermission else { return }
        testAfterGrant = false
        sendingTest = true
        permissionNote = ""
        reload()
        Task { [weak self] in
            let result = await GlintNotifications.sendTest()
            guard let self else { return }
            sendingTest = false
            services.checkNotificationAuthorization()
            guard section == .notifications else { return }
            permissionNote = result.description
            reload()
            if result == .blocked { explainBlockedTest() }
        }
    }

    @objc private func toggleAlerts(_ sender: NSSwitch) {
        permissionNote = ""
        services.setAlerts(sender.state == .on)
        reload()
    }
    @objc private func toggleLowQuotaAlerts(_ sender: NSSwitch) {
        services.setLowQuotaAlerts(sender.state == .on)
        reload()
    }
    @objc private func scan() { services.scan(); reload() }
    @objc private func quitApp() { NSApp.terminate(nil) }
}
