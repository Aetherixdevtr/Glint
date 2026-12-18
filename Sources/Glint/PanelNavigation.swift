import AppKit

enum PanelSection: Int, CaseIterable {
    case today, services, tasks, appearance, notifications, updates

    var title: String {
        switch self {
        case .today: "Bugün"
        case .services: "Servisler"
        case .tasks: "Görevler"
        case .appearance: "Görünüm"
        case .notifications: "Bildirimler"
        case .updates: "Güncellemeler"
        }
    }

    var heading: String {
        switch self {
        case .services: "Kota takibi"
        case .tasks: "Görev takibi"
        case .appearance: "Çentik görünümü"
        default: title
        }
    }

    var symbol: String {
        switch self {
        case .today: "calendar"
        case .services: "square.stack.3d.up"
        case .tasks: "waveform.path.ecg"
        case .appearance: "slider.horizontal.3"
        case .notifications: "bell"
        case .updates: "arrow.down.circle"
        }
    }
}

@MainActor
struct PanelNavigation {
    weak var target: SettingsWindow?
    let action: Selector

    @discardableResult
    func link(_ page: PanelCanvas, to section: PanelSection, frame: CGRect, title: String? = nil,
              icon: String? = nil, selected: Bool = false, id: String? = nil) -> SettingsButton {
        let label = title ?? section.title
        let button = SettingsButton(title: label, target: target, action: action)
        button.frame = frame
        button.tag = section.rawValue
        button.identifier = .init("panel." + (id ?? String(describing: section)))
        button.setAccessibilityLabel(label)
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 10
        button.isSelectedLink = selected
        button.linkIcon = icon ?? section.symbol
        if selected { button.setAccessibilityValue("Seçili") }
        page.addSubview(button)
        return button
    }

    func draw(on canvas: PanelCanvas, selected: PanelSection) {
        let ai: [PanelSection] = [.services, .tasks]
        let settings: [PanelSection] = [.appearance, .notifications, .updates]
        let inHub = ai.contains(selected)
        let inSettings = settings.contains(selected)

        canvas.symbol("sparkle", in: CGRect(x: 20, y: 43, width: 26, height: 26), size: 22, color: PanelTheme.accent)
        canvas.text("Glint", 50, 45, 17, .semibold)
        link(canvas, to: .today, frame: CGRect(x: 13, y: 88, width: 152, height: 33), selected: selected == .today)
        link(canvas, to: .services, frame: CGRect(x: 13, y: 122, width: 152, height: 33),
             title: "AI Hub", icon: "sparkles", selected: inHub, id: "ai")
        link(canvas, to: .appearance, frame: CGRect(x: 13, y: 559, width: 120, height: 34),
             title: "Ayarlar", icon: "gearshape", selected: inSettings, id: "settings")

        canvas.text("Planlandı", 24, 177, 11, .semibold, PanelTheme.muted)
        let planned = [("Pencereler", "macwindow.on.rectangle"), ("Çalışma alanları", "square.3.layers.3d"),
                       ("Dosya rafı", "tray"), ("Pano", "clipboard"), ("Araçlar", "wrench.and.screwdriver")]
        for (i, item) in planned.enumerated() {
            let y = CGFloat(204 + i * 31)
            canvas.symbol(item.1, in: CGRect(x: 23, y: y - 2, width: 20, height: 20), size: 14, color: PanelTheme.muted)
            canvas.text(item.0, 54, y, 13, .regular, PanelTheme.muted)
                .setAccessibilityLabel(item.0 + " · Planlandı")
        }

        let title = inSettings ? "Ayarlar" : inHub ? "AI Hub" : "Bugün"
        canvas.text(title, PanelTheme.contentX + PanelTheme.inset, 29, 20, .semibold)
        guard selected != .today else { return }
        let start = inHub ? PanelTheme.contentX + PanelTheme.inset : 313
        for (i, item) in (inHub ? ai : settings).enumerated() {
            link(canvas, to: item, frame: CGRect(x: start + CGFloat(i * 151), y: 74, width: 147, height: 34),
                 selected: selected == item)
        }
    }
}
