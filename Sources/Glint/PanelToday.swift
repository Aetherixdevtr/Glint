import AppKit
import GlintCore

/// A snapshot of the same measurements used by the notch. This view never starts a quota request.
@MainActor
final class PanelToday: PanelCanvas {
    private let services: Services
    private let date = NSTextField(labelWithString: "")
    private let quotas = PanelCanvas(frame: CGRect(x: 501, y: 338, width: 295, height: 158))
    private var rows: [Row] = []
    private var timer: Timer?

    init(services: Services, navigation: PanelNavigation) {
        self.services = services
        super.init(frame: CGRect(x: PanelTheme.contentX, y: 25, width: 796, height: 581))
        date.font = .systemFont(ofSize: 13)
        date.textColor = PanelTheme.secondary
        addSubview(date)

        text("Çalışma alanları", PanelTheme.inset, 51, 18, .semibold)
        planned(right: bounds.width - PanelTheme.inset, y: 54)
        let width = (bounds.width - 2 * PanelTheme.gap) / 3
        for (index, example) in PanelScene.allCases.enumerated() {
            let x = (width + PanelTheme.gap) * CGFloat(index)
            let frame = CGRect(x: x, y: 88, width: width, height: 162)
            let scene = PanelArtwork(frame: frame)
            scene.scene = example
            scene.setAccessibilityElement(false)
            addSubview(scene)
            symbol(example.icon, in: CGRect(x: x + 9, y: 256, width: 23, height: 22), size: 16, color: PanelTheme.accent)
            text(example.title, x + 39, 258, 14, .medium)
        }

        text("Pencere düzeni", PanelTheme.inset, 307, 17, .semibold)
        planned(right: 464, y: 309)
        let layouts = ["İkiye böl", "Ana + 2", "Üç sütun", "Dörde böl"]
        for (i, name) in layouts.enumerated() {
            let x = PanelTheme.inset + CGFloat(118 * i)
            let layout = box(x, 351, 100, 68, color: PanelTheme.color(0x192B42), radius: 10)
            for rect in Self.templateFrames[i] {
                layout.box(rect.minX, rect.minY, rect.width, rect.height,
                           color: PanelTheme.color(0x516D90), radius: 4)
            }
            let caption = text(name, x, 427, 12, .regular, PanelTheme.secondary)
            caption.frame.size.width = 100
            caption.alignment = .center
        }
        symbol("display", in: CGRect(x: 12, y: 460, width: 20, height: 21), size: 14, color: PanelTheme.muted)
        text("Ekranlar arası taşıma", 39, 463, 12, .regular, PanelTheme.muted)

        text("Kalan kotalar", 501, 307, 17, .semibold)
        let hub = navigation.link(self, to: .services, frame: CGRect(x: 725, y: 303, width: 71, height: 30),
                                  title: "AI Hub ↗", id: "quotaHub")
        hub.linkIcon = nil
        hub.font = .systemFont(ofSize: 13, weight: .medium)
        hub.contentTintColor = PanelTheme.accent
        addSubview(quotas)
        rule(498)
        text("Hızlı erişim", PanelTheme.inset, 511, 17, .semibold)
        for (i, destination) in [PanelSection.appearance, .tasks, .notifications, .updates].enumerated() {
            let frame = CGRect(x: 4 + 200 * i, y: 541, width: 185, height: 36)
            let button = navigation.link(self, to: destination, frame: frame, id: "shortcut.\(destination)")
            button.accentIcon = true
        }
    }

    required init?(coder: NSCoder) { nil }

    private func planned(right: CGFloat, y: CGFloat) {
        let label = text("Planlandı", 0, y, 12, .regular, PanelTheme.muted)
        label.frame.origin.x = right - label.frame.width
        symbol("clock", in: CGRect(x: label.frame.minX - 20, y: y - 1, width: 17, height: 17),
               size: 12, color: PanelTheme.muted)
    }

    private static let templateFrames: [[CGRect]] = {
        let left = CGRect(x: 6, y: 6, width: 42, height: 56)
        let top = CGRect(x: 52, y: 6, width: 42, height: 26)
        let bottom = top.offsetBy(dx: 0, dy: 30)
        return [[left, left.offsetBy(dx: 46, dy: 0)], [left, top, bottom],
                [6, 36, 66].map { CGRect(x: $0, y: 6, width: 27, height: 56) },
                [top.offsetBy(dx: -46, dy: 0), bottom.offsetBy(dx: -46, dy: 0), top, bottom]]
    }()

    private struct Row: Equatable {
        let source: Assistant
        let limit: Limit?
        let detail: String
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func update() {
        let now = Date()
        let today = now.formatted(.dateTime.day().month(.wide).weekday(.wide).locale(Locale(identifier: "tr_TR")))
        if date.stringValue != today {
            date.stringValue = today
            date.sizeToFit()
            date.setFrameOrigin(CGPoint(x: 84, y: 9))
        }

        let connected = services.groups
        var boundaries: [Date] = []
        let snapshot = Assistant.quotaSources.map { source -> Row in
            guard connected.contains(source), ServicePrivacy.permits(source) else {
                return Row(source: source, limit: nil, detail: connected.contains(source) ? "Kota izni kapalı" : "Bağlı değil")
            }
            guard let reading = services.readings[source], !services.failed.contains(source),
                  let limit = reading.current(at: now).min(by: { $0.remaining < $1.remaining }) else {
                return Row(source: source, limit: nil, detail: services.busy.contains(source) ? "Yenileniyor…" : "Güncel veri yok")
            }
            boundaries.append(reading.freshUntil)
            var detail = limit.title
            if let reset = limit.reset {
                boundaries.append(reset)
                if let next = QuotaCountdown.nextUpdate(from: now, to: reset),
                   let countdown = QuotaCountdown.text(from: now, to: reset) {
                    boundaries.append(next)
                    detail += " · " + countdown
                }
            }
            return Row(source: source, limit: limit, detail: detail)
        }
        if rows != snapshot {
            rows = snapshot
            showQuotas()
        }

        // Wake only at the next text or validity boundary, and only while the panel is on screen.
        guard window?.occlusionState.contains(.visible) == true, let next = boundaries.min() else { stop(); return }
        if timer?.isValid == true, timer?.fireDate == next { return }
        stop()
        let refresh = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(refresh, forMode: .common)
        timer = refresh
    }

    private func showQuotas() {
        quotas.subviews.forEach { $0.removeFromSuperview() }
        for (i, row) in rows.enumerated() {
            let y = CGFloat(i * 39)
            let logo = NSImageView(image: row.source.brand.icon(size: 25))
            logo.contentTintColor = .white
            logo.frame = CGRect(x: 0, y: y + 5, width: 25, height: 25)
            logo.setAccessibilityElement(false)
            quotas.addSubview(logo)
            let name = quotas.text(row.source.groupName, 33, y + (row.limit == nil ? 9 : 0), 13, .medium)
            guard let limit = row.limit else {
                let status = quotas.text(row.detail, 155, y + 10, 12, .regular, PanelTheme.muted)
                status.frame.size.width = 135
                status.alignment = .right
                continue
            }
            let detail = quotas.text(row.detail, 33, y + 17, 11, .regular, PanelTheme.secondary)
            detail.frame.size.width = 254
            detail.lineBreakMode = .byTruncatingTail
            detail.toolTip = row.detail
            quotas.text("%\(limit.percent)", name.frame.maxX + 4, y, 13, .semibold, PanelTheme.accent)
            let track = quotas.box(154, y + 5, 136, 7, color: PanelTheme.control, radius: 3.5)
            let amount = track.bounds.width * CGFloat(limit.remaining / 100)
            if amount > 0 {
                let tint = row.source.brand.tint.highlight(withLevel: 0.2) ?? row.source.brand.tint
                track.box(0, 0, amount, 7, color: tint, radius: 3.5)
            }
        }
    }
}
