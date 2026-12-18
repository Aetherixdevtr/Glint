import AppKit
import GlintCore
import GlintUpdates

@MainActor
private final class NotchPanel: NSPanel {
    var expanded = false
    var closeDetails: (() -> Void)?
    override var canBecomeKey: Bool { expanded }
    override func cancelOperation(_ sender: Any?) { closeDetails?() }
    override func sendEvent(_ event: NSEvent) {
        if expanded && event.type == .keyDown && event.keyCode == 53 {
            closeDetails?()
            return
        }
        super.sendEvent(event)
    }
}

@MainActor
private final class Container: NSView {
    override var isFlipped: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let notch = NotchButton(frame: .zero)
    private let container = Container()
    private let services = Services()
    private var updates: UpdateController?
    private var settings: SettingsWindow?
    private var lastFocused: Assistant?
    private var dashboard: DashboardView?
    private var closing: DashboardView?
    private var compactSize = CGSize.zero
    private var outsideClick: Any?
    private var localClick: Any?
    private let activity = ActivityCoordinator()
    private let panel = NotchPanel(
        contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered, defer: true
    )
    private var selectedDisplay: CGDirectDisplayID?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hidesOnDeactivate = false
        panel.hasShadow = false
        panel.isMovable = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        container.wantsLayer = true
        panel.contentView = container
        container.addSubview(notch.panelBackground)
        container.addSubview(notch.effects)
        container.addSubview(notch)
        panel.closeDetails = { [weak self] in self?.collapse() }
        notch.alternateAction = { [weak self] in self?.showMenu() }
        notch.target = self
        notch.action = #selector(toggleDashboard)
        notch.isBordered = false
        notch.title = ""
        notch.focusRingType = .none
        notch.setAccessibilityIdentifier("GlintNotch")
        NotificationCenter.default.addObserver(
            self, selector: #selector(placeNotch),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(self, selector: #selector(placeNotch),
                              name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(placeNotch),
                              name: NSWorkspace.didWakeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(updateFocus),
                              name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(notch, selector: #selector(NotchButton.updateMotion),
                              name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        NotificationCenter.default.addObserver(notch, selector: #selector(NotchButton.updateMotion),
                                               name: .NSProcessInfoPowerStateDidChange, object: nil)
        NotificationCenter.default.addObserver(notch, selector: #selector(NotchButton.updateMotion),
                                               name: NSWindow.didChangeOcclusionStateNotification, object: panel)
        services.changed = { [weak self] in self?.synchronize() }
        activity.changed = { [weak self] in self?.synchronize() }
        services.start()
        updates = UpdateController()
        for event in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didWakeNotification] {
            workspace.addObserver(self, selector: #selector(rescan), name: event, object: nil)
        }
        placeNotch()
        updateFocus()
        notch.updateMotion()
    }

    func applicationWillTerminate(_ notification: Notification) {
        activity.stop()
        services.stopAll()
    }

    @objc private func placeNotch() {
        if let closing {
            closing.removeFromSuperview()
            self.closing = nil
            notch.expanded = false
            container.layer?.mask = nil
        }
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.displayID == selectedDisplay }) ?? screens.first else {
            panel.orderOut(nil)
            return
        }
        let layout = NotchLayout(screen: screen.frame,
                                  safeTop: screen.safeAreaInsets.top,
                                  leftArea: screen.auxiliaryTopLeftArea,
                                  rightArea: screen.auxiliaryTopRightArea)
        var frame = layout.frame
        compactSize = frame.size
        notch.headerHeight = frame.height
        notch.wrapsCamera = layout.wrapsCamera
        if let dashboard {
            frame.size.width = max(frame.width, dashboard.bounds.width)
            frame.origin.x = (layout.frame.midX - frame.width / 2).rounded(.down)
            frame.origin.y -= dashboard.bounds.height
            frame.size.height += dashboard.bounds.height
            dashboard.setFrameOrigin(NSPoint(x: (frame.width - dashboard.bounds.width) / 2,
                                             y: notch.headerHeight))
        }
        if frame != panel.frame { container.layer?.mask = nil }
        panel.setFrame(frame, display: true)
        notch.frame = container.bounds
        notch.needsLayout = true
        notch.layoutSubtreeIfNeeded()
        panel.orderFrontRegardless()
    }

    @objc private func rescan() {
        activity.wake()
        let prior = services.detected
        services.scan()
        if services.detected != prior {
            collapse()
            settings?.reload()
        }
        updateFocus()
    }

    @objc private func updateFocus() {
        guard !services.enabled.isEmpty else {
            synchronize()
            return
        }
        let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if let current = services.enabled.first(where: { $0.bundleID == id }) {
            lastFocused = current
        }
        synchronize()
        if services.withLimit, let service = notch.displayed { services.refresh(service) }
    }

    private func synchronize() {
        let enabled = services.enabled
        if let current = lastFocused, !enabled.contains(current) { lastFocused = nil }
        if let preview = notch.preview, !enabled.contains(preview) { notch.preview = nil }
        activity.synchronize(enabled: enabled)
        let task = activity.foremost
        let current = task?.service ?? lastFocused ?? enabled.first(where: { $0 == .codex }) ?? enabled.first
        let value = (task?.service ?? notch.preview ?? current).flatMap { services.readings[$0.quotaSource]?.compact(at: Date()) }
        notch.present(current, percentage: value, withLimit: services.withLimit, activity: task?.state ?? .idle)
        settings?.updatePermissions()
        settings?.updateTaskLabels()
        settings?.updateToday()
        if let dashboard, dashboard.initialGroups != services.groups {
            collapse()
            return
        }
        if notch.glassPanel != services.glass { notch.glassPanel = services.glass }
        dashboard?.update()
        updateVisibleServices()
    }

    private func updateVisibleServices() {
        services.visibleServices = [services.withLimit ? notch.displayed : nil, dashboard?.selected].compactMap { $0 }
    }

    @objc private func openSettings() {
        let needsSetup = dashboard?.selected.map {
            !ServicePrivacy.permits($0) || ($0 == .claude && services.readings[$0] == nil)
        } ?? false
        collapse()
        if settings == nil {
            guard let updates else { return }
            let window = SettingsWindow(services: services, updates: updates)
            window.taskStatus = { [weak self] service in self?.activity.status(for: service) }
            window.onActivityChange = { [weak self] in self?.synchronize() }
            window.onContent = { [weak self] in self?.updateFocus() }
            window.onEffect = { [weak self] effect in self?.notch.effect = effect }
            window.onClose = { [weak self] in self?.settings = nil }
            settings = window
        }
        if needsSetup { settings?.showServices() }
        NSApp.activate(ignoringOtherApps: true)
        settings?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleDashboard() {
        if services.enabled.isEmpty {
            openSettings()
            settings?.showServices()
            return
        }
        guard dashboard == nil else {
            collapse()
            return
        }
        if closing != nil { placeNotch() }
        let view = DashboardView(selected: notch.displayed, services: services)
        view.selectionChanged = { [weak self] in self?.updateVisibleServices() }
        view.resized = { [weak self] in self?.placeNotch() }
        view.options.target = self
        view.options.action = #selector(openSettings)
        dashboard = view
        notch.expanded = true
        panel.expanded = true
        container.addSubview(view)
        placeNotch()
        panel.makeKey()
        synchronize()
        if let selected = view.selected { services.refresh(selected, force: selected == .claude) }
        guard dashboard === view else { return }
        animateIsland(view, opening: true)
        localClick = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            if let self, event.window !== self.panel { self.collapse() }
            return event
        }
        outsideClick = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in self?.collapse() }
    }

    private func collapse() {
        guard let dashboard else { return }
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        if let localClick { NSEvent.removeMonitor(localClick) }
        localClick = nil
        dashboard.resized = nil
        closing = dashboard
        self.dashboard = nil
        panel.resignKey()
        panel.expanded = false
        synchronize()
        animateIsland(dashboard, opening: false)
    }

    private func animateIsland(_ view: DashboardView, opening: Bool) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              let root = container.layer, let content = view.layer else {
            finishIslandTransition()
            return
        }
        // Keep the window fixed at its full size. Only the top-centred silhouette moves.
        let full = container.bounds.size
        func shape(_ fraction: CGFloat) -> CGPath {
            let width = compactSize.width + (full.width - compactSize.width) * fraction
            let height = compactSize.height + (full.height - compactSize.height) * fraction
            var offset = CGAffineTransform(translationX: (full.width - width) / 2, y: 0)
            return EdgeLight.outline(in: CGRect(x: 0, y: 0, width: width, height: height)).copy(using: &offset)!
        }
        let current = (root.mask as? CAShapeLayer)?.presentation()?.path
        let mask = CAShapeLayer()
        mask.frame = container.bounds
        let motion = CAKeyframeAnimation(keyPath: "path")
        motion.duration = opening ? 0.39 : 0.23
        motion.values = opening ? [shape(0), shape(1), shape(0.975), shape(1)] : [current ?? shape(1), shape(0)]
        motion.keyTimes = opening ? [0, 0.62, 0.8, 1] : [0, 1]
        let settle = CAMediaTimingFunction(name: .easeInEaseOut)
        motion.timingFunctions = opening ? [CAMediaTimingFunction(controlPoints: 0.2, 0.65, 0.3, 1), settle, settle] : [settle]

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self, weak mask] in
            Task { @MainActor in
                guard let self, let mask, self.container.layer?.mask === mask else { return }
                self.finishIslandTransition()
            }
        }
        mask.path = shape(opening ? 1 : 0)
        root.mask = mask
        mask.add(motion, forKey: "island")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = opening ? 0 : (content.presentation()?.opacity ?? 1)
        fade.toValue = opening ? 1 : 0
        fade.duration = opening ? 0.22 : 0.14
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        content.add(fade, forKey: "islandFade")
        CATransaction.commit()
    }

    private func finishIslandTransition() {
        container.layer?.mask = nil
        dashboard?.layer?.removeAnimation(forKey: "islandFade")
        if closing != nil { placeNotch() }
    }

    @objc private func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let preferences = menu.addItem(withTitle: "Glint Ayarları…", action: #selector(openSettings), keyEquivalent: ",")
        preferences.target = self
        menu.addItem(withTitle: notch.status, action: nil, keyEquivalent: "").isEnabled = false
        menu.addItem(.separator())
        let effects = NSMenu()
        let effectItem = menu.addItem(withTitle: "Efekt", action: nil, keyEquivalent: "")
        menu.setSubmenu(effects, for: effectItem)
        for effect in NotchEffect.allCases {
            let item = effects.addItem(withTitle: effect.title, action: #selector(chooseEffect(_:)),
                                       keyEquivalent: "")
            item.target = self
            item.representedObject = effect
            item.state = notch.effect == effect ? .on : .off
        }
        let colors = NSMenu()
        let preview = menu.addItem(withTitle: "Renk önizlemesi", action: nil, keyEquivalent: "")
        menu.setSubmenu(colors, for: preview)
        for option in [nil] + services.groups.map({ group in services.enabled.first { $0.quotaSource == group } }) {
            let item = colors.addItem(withTitle: option?.groupName ?? "Otomatik",
                                      action: #selector(previewColor(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = option
            item.state = notch.preview == option ? .on : .off
        }
        for screen in NSScreen.screens {
            let item = menu.addItem(withTitle: screen.localizedName, action: #selector(moveNotch(_:)),
                                    keyEquivalent: "")
            item.target = self
            item.representedObject = screen.displayID
            item.state = screen == panel.screen ? .on : .off
        }
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Glint’ten Çık", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q")
        quit.target = NSApp
        let anchor = NSPoint(x: notch.bounds.midX - menu.size.width / 2, y: notch.bounds.maxY + 4)
        menu.popUp(positioning: nil, at: anchor, in: notch)
    }

    @objc private func chooseEffect(_ sender: NSMenuItem) {
        guard let effect = sender.representedObject as? NotchEffect else { return }
        effect.save()
        notch.effect = effect
        settings?.reload()
        collapse()
    }

    @objc private func previewColor(_ sender: NSMenuItem) {
        notch.preview = sender.representedObject as? Assistant
        collapse()
        updateFocus()
    }

    @objc private func moveNotch(_ sender: NSMenuItem) {
        selectedDisplay = sender.representedObject as? CGDirectDisplayID
        placeNotch()
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
