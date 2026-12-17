import AppKit
import GlintCore
import GlintUpdates

@MainActor
private class Canvas: NSView {
    override var isFlipped: Bool { true }

    @discardableResult
    func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat,
             color: NSColor, radius: CGFloat = 14) -> Canvas {
        let box = Canvas(frame: CGRect(x: x, y: y, width: w, height: h))
        box.wantsLayer = true
        box.layer?.backgroundColor = color.cgColor
        box.layer?.cornerRadius = radius
        box.layer?.cornerCurve = .continuous
        addSubview(box)
        return box
    }

    func rule(_ y: CGFloat, inset: CGFloat = 0) {
        box(inset, y, bounds.width - inset, 1, color: .white.withAlphaComponent(0.065), radius: 0)
    }

    func symbol(_ name: String, in rect: CGRect, size: CGFloat, color: NSColor) {
        let view = NSImageView(frame: rect)
        view.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        view.symbolConfiguration = .init(pointSize: size, weight: .medium)
        view.contentTintColor = color
        view.setAccessibilityElement(false)
        addSubview(view)
    }

    @discardableResult
    func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
              _ weight: NSFont.Weight = .regular, _ color: NSColor = .white) -> NSTextField {
        let label = NSTextField(labelWithString: value)
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.sizeToFit()
        label.setFrameOrigin(CGPoint(x: x, y: y))
        addSubview(label)
        return label
    }
}

@MainActor
final class SettingsWindow: NSWindow, NSWindowDelegate {
    private let updates: UpdateController
    private let services: Services
    private let canvas = Canvas()
    private let preview = NotchButton(frame: CGRect(x: 175, y: 0, width: 192, height: 34))
    private var sectionIndex = 0
    private var sample: Assistant = .chatGPT
    private weak var effectMenu: NSPopUpButton?
    private var serviceButtons: [SettingsButton] = []
    private let accent = NSColor(srgbRed: 0.71, green: 0.64, blue: 1, alpha: 1)
    private let muted = NSColor(srgbRed: 0.65, green: 0.66, blue: 0.71, alpha: 1)
    private let surface = NSColor(srgbRed: 0.155, green: 0.155, blue: 0.18, alpha: 1)
    private var permissionNote = ""
    private var previewEvent = LimitEvent.renewed
    private let previewEvents: [LimitEvent] = [.exhausted, .renewed, .lowQuota]
    private weak var previewMessage: NSTextField?
    var taskStatus: ((Assistant) -> (received: Bool, activity: Activity)?)?
    private var taskButtons: [Assistant: SettingsButton] = [:]
    private var taskDots: [Assistant: Canvas] = [:]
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
        super.init(contentRect: CGRect(x: 0, y: 0, width: 600, height: 536),
                   styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        updates.changed = { [weak self] in
            if self?.sectionIndex == 4 { self?.reload() }
        }
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        title = "Glint Ayarları"
        isMovableByWindowBackground = true
        appearance = NSAppearance(named: .darkAqua)
        titlebarSeparatorStyle = .none
        isOpaque = true
        backgroundColor = NSColor(srgbRed: 0.092, green: 0.092, blue: 0.108, alpha: 1)
        contentView = canvas
        delegate = self
        NSWorkspace.shared.notificationCenter.addObserver(preview, selector: #selector(NotchButton.updateMotion),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(preview, selector: #selector(NotchButton.updateMotion),
            name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(checkConnections),
            name: NSApplication.didBecomeActiveNotification, object: nil)
        center()
        reload()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { performClose(nil) }

    func windowWillClose(_ notification: Notification) {
        cancelChecks()
        onClose?()
    }
    func windowDidChangeOcclusionState(_ notification: Notification) { preview.updateMotion() }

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
    private func headerAction(_ page: Canvas, _ title: String, _ symbol: String, _ action: Selector) -> SettingsButton {
        let b = button(page, title, symbol, .zero, action)
        let width = ceil(b.intrinsicContentSize.width) + 20
        b.frame = CGRect(x: 542 - width, y: 0, width: width, height: 26)
        b.fill = surface
        b.contentTintColor = .white
        return b
    }

    func reload() {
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

        let bar = canvas.box(0, 0, 600, 82, color: NSColor(srgbRed: 0.071, green: 0.071, blue: 0.085, alpha: 1), radius: 0)
        let mark = NSImageView(frame: CGRect(x: 240, y: 8, width: 24, height: 24))
        mark.image = NSApp.applicationIconImage
        mark.imageScaling = .scaleProportionallyUpOrDown
        mark.setAccessibilityElement(false)
        bar.addSubview(mark)
        bar.text("Glint Ayarları", 268, 12, 13, .semibold)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1"
        let quit = button(bar, "", "power", CGRect(x: 555, y: 7, width: 28, height: 26), #selector(quitApp))
        quit.toolTip = "Glint’ten çık · Sürüm " + version
        quit.setAccessibilityLabel("Glint’ten çık")
        let names = ["Görünüm", "Servisler", "Bildirimler", "Görevler", "Güncelleme"]
        let icons = ["slider.horizontal.3", "square.stack.3d.up", "bell", "waveform.path.ecg", "arrow.down.circle"]
        bar.rule(81)
        for i in names.indices {
            let active = sectionIndex == i
            let x = CGFloat(10 + i * 116)
            let item = button(bar, names[i], icons[i], CGRect(x: x, y: 41, width: 116, height: 34),
                              #selector(changeTab(_:)), tag: i)
            item.font = .systemFont(ofSize: 13, weight: active ? .semibold : .medium)
            item.contentTintColor = active ? accent : muted
            item.setAccessibilityValue(active ? "Seçili" : "")
            if active { bar.box(x + 9, 80, 98, 2, color: accent, radius: 1) }
        }
        let page = canvas.box(29, 104, 542, 416, color: .clear, radius: 0)
        let headings = ["Çentik görünümü", "Kota takibi", "Bildirimler", "Görev takibi", "Güncellemeler"]
        page.text(headings[sectionIndex], 0, 0, 21, .semibold)
        switch sectionIndex {
        case 0: appearancePage(page)
        case 1: servicePage(page)
        case 2: notificationPage(page)
        case 3: tasksPage(page)
        default: updatesPage(page)
        }
    }

    private func updatesPage(_ page: Canvas) {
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
        status.frame = CGRect(x: 0, y: 166, width: 536, height: 62)
        page.addSubview(status)
        if updates.notes != nil && !updates.installed {
            let notes = button(page, "Sürüm notları", "arrow.up.right",
                               CGRect(x: 0, y: 233, width: 130, height: 30), #selector(showRelease))
            notes.contentTintColor = accent
            if updates.canInstall {
                let install = button(page, "Güncelle", "arrow.down.circle",
                                     CGRect(x: 417, y: 233, width: 125, height: 30), #selector(confirmUpdate))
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
        alert.informativeText = updates.channel + " üzerinden yeni sürüm indirilip kurulacak. Bu işlem birkaç dakika sürebilir. İşlem bitene kadar Glint’i açık tut."
        alert.addButton(withTitle: "Şimdi güncelle")
        alert.addButton(withTitle: "Daha sonra")
        alert.beginSheetModal(for: self) { [weak self] result in
            if result == .alertFirstButtonReturn { self?.updates.install() }
        }
    }

    private func providerList(_ page: Canvas, count: Int) -> Canvas {
        let list = page.box(0, 63, 542, CGFloat(63 * count + 1), color: .clear, radius: 0)
        for index in 0...count { list.rule(CGFloat(index * 63)) }
        return list
    }

    private func provider(_ service: Assistant, name: String, in list: Canvas, y: CGFloat) {
        let icon = NSImageView(image: service.icon(size: 36))
        icon.frame = CGRect(x: 0, y: y + 14, width: 36, height: 36)
        icon.setAccessibilityElement(false)
        list.addSubview(icon)
        list.text(name, 47, y + 13, 13, .semibold)
    }

    private func appearancePage(_ page: Canvas) {
        let sky = SettingsLandscape(frame: CGRect(x: 0, y: 47, width: 542, height: 146))
        sky.wantsLayer = true
        sky.layer?.cornerRadius = 12
        sky.layer?.masksToBounds = true
        page.addSubview(sky)
        preview.isBordered = false
        preview.title = ""
        preview.setAccessibilityLabel("Çentik önizlemesi")
        sky.addSubview(preview.effects)
        sky.addSubview(preview)
        let dockWidth = CGFloat(Assistant.brands.count * 34 + 6)
        let dock = Canvas(frame: CGRect(x: (542 - dockWidth) / 2, y: 98, width: dockWidth, height: 34))
        dock.wantsLayer = true
        dock.layer?.cornerRadius = 10
        dock.layer?.backgroundColor = NSColor(srgbRed: 0.075, green: 0.065, blue: 0.13, alpha: 1).cgColor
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
        let menu = NSPopUpButton(frame: CGRect(x: 329, y: 228, width: 151, height: 26))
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
                           CGRect(x: previous ? 486 : 516, y: 228, width: 26, height: 26),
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
        mode.frame = CGRect(x: 342, y: 304, width: 200, height: 26)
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

    private func addSwitch(_ parent: Canvas, y: CGFloat, on: Bool, action: Selector, name: String,
                           tag: Int = 0, enabled: Bool = true) {
        let control = NSSwitch()
        control.controlSize = .small
        control.sizeToFit()
        control.setFrameOrigin(CGPoint(x: 542 - control.frame.width, y: y + (24 - control.frame.height) / 2))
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
        sectionIndex = 1
        reload()
    }

    private func servicePage(_ page: Canvas) {
        headerAction(page, "Yeniden tara", "arrow.clockwise", #selector(scan))
        page.text("Kotasını takip etmek istediğin servisleri seç.", 0, 32, 12, .regular, muted)
        let list = providerList(page, count: Assistant.quotaSources.count)
        for (i, service) in Assistant.quotaSources.enumerated() {
            let y = CGFloat(63 * i)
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
            list.text(detail, 47, y + 34, 12, .regular, muted)
            if let url = service.usagePage {
                let web = button(list, "", "arrow.up.right", CGRect(x: 368, y: y + 18, width: 27, height: 27),
                                 #selector(openUsage(_:)), tag: i)
                web.toolTip = url.absoluteString
                web.setAccessibilityLabel(service.groupName + " kullanım sayfasını aç")
            }
            let hasSources = service == .claude || service == .antigravity || service == .grok
            if detected && granted && (hasSources || !ServicePrivacy.permits(service)) {
                let help = button(list, hasSources ? "Kaynak" : "Kota izni", "chevron.down",
                                  CGRect(x: 405, y: y + 19, width: 79, height: 25), #selector(requestQuota(_:)), tag: i)
                help.fill = surface
                help.imagePosition = .imageTrailing
            }
            if detected || granted {
                addSwitch(list, y: y + 20, on: granted, action: #selector(toggleService(_:)),
                          name: service.groupName, tag: i)
            }
        }
        let status = button(page, "Claude Code bağlantısı", "terminal", CGRect(x: 369, y: 327, width: 173, height: 26), #selector(claudeSetup))
        status.contentTintColor = accent
        page.text("Hesap ve erişim", 0, 334, 13, .medium)
        page.text("Kota, bağlı hesaba aittir. Masaüstünde farklı bir hesap açık olabilir.", 0, 360, 12, .regular, muted)
        page.text("Ok simgesi kullanım sayfasını açar. Glint tarayıcı verilerini okumaz.", 0, 379, 12, .regular, muted)
        page.text("Erişimi kapattığında sorgular durur ve kota verileri bellekten silinir.", 0, 398, 12, .regular, muted)
    }

    func updatePermissions() {
        guard sectionIndex == 2, lastAccess != services.access else { return }
        if testAfterGrant && services.allowed {
            testAfterGrant = false
            sendTestNotification()
            return
        }
        if !sendingTest { permissionNote = "" }
        reload()
    }

    private func notificationPage(_ page: Canvas) {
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
                                CGRect(x: 405, y: 194, width: 137, height: 25),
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
        events.frame = CGRect(x: 242, y: 245, width: 300, height: 26)
        events.setAccessibilityLabel("Bildirim örneği")
        page.addSubview(events)
        let scene = NotificationPreview(frame: CGRect(x: 0, y: 278, width: 542, height: 93))
        scene.wantsLayer = true
        scene.layer?.cornerRadius = 12
        scene.layer?.cornerCurve = .continuous
        scene.layer?.masksToBounds = true
        page.addSubview(scene)
        let overlay = Canvas(frame: scene.bounds)
        scene.addSubview(overlay)
        let banner = overlay.box(86, 12, 370, 68, color: surface, radius: 15)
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

        Claude Code bağlantısını sonraki ekranda kurabilirsin. Kota için desteklenen bir plan ve ilk yanıttan sonra gelen kullanım verisi gerekir.
        """
        sheet.addButton(withTitle: "Otomatik")
        sheet.addButton(withTitle: "Yalnızca Desktop")
        sheet.addButton(withTitle: "Yalnızca Claude Code")
        sheet.addButton(withTitle: "Vazgeç").keyEquivalent = "\u{1b}"
        sheet.beginSheetModal(for: self) { [weak self] response in
            guard let self else { return }
            let source: ClaudeSource
            switch response {
            case .alertFirstButtonReturn: source = .automatic
            case .alertSecondButtonReturn: source = .desktop
            case .alertThirdButtonReturn: source = .cli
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
        guard sectionIndex == 3, !taskLabels.isEmpty else { return }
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
            action.frame = CGRect(x: 503 - width, y: action.frame.minY, width: width, height: 25)
            action.toolTip = launchesApp ? service.rawValue + " uygulamasını aç" : nil
            action.setAccessibilityLabel(action.toolTip ?? service.rawValue + " · " + title)
            action.fill = title == "Bağla" ? NSColor(srgbRed: 0.21, green: 0.18, blue: 0.32, alpha: 1) : surface
            action.contentTintColor = title == "Bağla" ? NSColor(srgbRed: 0.81, green: 0.76, blue: 1, alpha: 1) : .white
        }
    }

    private func tasksPage(_ page: Canvas) {
        page.text("Arka plandaki görevleri ve izin isteklerini çentikte gör.", 0, 32, 12, .regular, muted)
        headerAction(page, "Kontrol et", "arrow.clockwise", #selector(checkConnections))
        let list = providerList(page, count: taskProviders.count)
        for (i, service) in taskProviders.enumerated() {
            let y = CGFloat(63 * i)
            let name = service == .claude ? "Claude Code" : service.rawValue
            provider(service, name: name, in: list, y: y)
            taskDots[service] = list.box(49, y + 39, 6, 6, color: muted, radius: 3)
            let label = list.text("", 60, y + 34, 12, .regular, muted)
            label.frame = CGRect(x: 60, y: y + 34, width: 320, height: 18)
            label.lineBreakMode = .byTruncatingTail
            taskLabels[service] = label
            taskButtons[service] = button(list, "", "", CGRect(x: 443, y: y + 19, width: 60, height: 25),
                                          #selector(taskAction(_:)), tag: i)
            let more = button(list, "", "ellipsis", CGRect(x: 514, y: y + 18, width: 28, height: 27),
                              #selector(manageTasks(_:)), tag: i)
            more.setAccessibilityLabel(name + " bağlantı seçenekleri")
            more.toolTip = "Bağlantı bilgileri ve kaldırma"
        }
        checkConnections()
        let privacy = page.box(0, 334, 542, 81, color: NSColor(srgbRed: 0.122, green: 0.119, blue: 0.15, alpha: 1), radius: 10)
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

    @objc private func changeTab(_ sender: NSButton) {
        if sender.tag != 2 { testAfterGrant = false; permissionNote = "" }
        sectionIndex = sender.tag
        if sectionIndex == 2 { services.checkNotificationAuthorization() }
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
        guard sectionIndex == 2, attachedSheet == nil else { return }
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
            guard sectionIndex == 2 else { return }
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
            guard sectionIndex == 2 else { return }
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
