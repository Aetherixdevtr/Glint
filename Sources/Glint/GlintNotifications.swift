import UserNotifications
import Foundation
import GlintCore

final class GlintNotifications: NSObject, UNUserNotificationCenterDelegate {
    @MainActor private static let presenter = GlintNotifications()

    @MainActor static func startPresentation() {
        UNUserNotificationCenter.current().delegate = presenter
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    static func message(_ event: LimitEvent, percent: Int) -> String {
        switch event {
        case .exhausted: "Kullanım limitin doldu."
        case .renewed: "Kotan yenilendi. %\(percent) kullanım hakkın var."
        case .lowQuota: "Kalan kotan %\(LowQuotaHistory.threshold)’nin altına düştü."
        }
    }

    @MainActor static func deliver(_ service: Assistant, events: [(Limit, LimitEvent)],
                                   isCurrent: (Limit, LimitEvent) -> Bool) async -> Bool {
        guard await access().permitted else { return false }
        let center = UNUserNotificationCenter.current()
        var accepted = true
        for (limit, event) in events {
            guard isCurrent(limit, event) else { continue }
            let content = UNMutableNotificationContent()
            content.title = service.groupName + " · " + limit.title
            content.body = message(event, percent: limit.percent)
            content.sound = .default
            let id = UUID().uuidString
            let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
            do {
                try await center.add(request)
                if !isCurrent(limit, event) {
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    center.removeDeliveredNotifications(withIdentifiers: [id])
                }
            } catch { accepted = false }
        }
        return accepted
    }

    enum Access: String {
        case undecided, denied, quiet, allowed, unavailable

        var permitted: Bool { self == .quiet || self == .allowed }
        var description: String {
            switch self {
            case .undecided: "macOS henüz bildirim izni istemedi."
            case .denied: "macOS bildirim izni kapalı."
            case .quiet: "macOS izni açık. Bildirimler sessiz veya afişler kapalı."
            case .allowed: "macOS bildirim izni açık."
            case .unavailable: "Bildirim izni kontrol edilemedi."
            }
        }
    }

    static func access(request: Bool = false) async -> Access {
        let center = UNUserNotificationCenter.current()
        var settings = await center.notificationSettings()
        if request && settings.authorizationStatus == .notDetermined {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch { return .unavailable }
            settings = await center.notificationSettings()
        }
        switch settings.authorizationStatus {
        case .authorized:
            return settings.alertSetting == .enabled && settings.alertStyle != .none ? .allowed : .quiet
        case .provisional: return .quiet
        case .denied: return .denied
        case .notDetermined: return .undecided
        default: return .unavailable
        }
    }

    enum TestResult: String {
        case blocked, failed, accepted, delivered

        var description: String {
            switch self {
            case .blocked: "Bildirim için macOS izni gerekiyor."
            case .failed: "macOS test bildirimini kabul etmedi."
            case .accepted: "Test macOS’a iletildi. Görünmüyorsa Odak ayarlarını kontrol et."
            case .delivered: "Test bildirimi Bildirim Merkezi’ne ulaştı."
            }
        }
    }

    static func sendTest() async -> TestResult {
        guard await access(request: true).permitted else { return .blocked }
        let center = UNUserNotificationCenter.current()
        let content = UNMutableNotificationContent()
        content.title = "Glint · Test bildirimi"
        content.body = "Örnek · Haftalık kotan yenilendi. %100 kullanım hakkın var."
        content.sound = .default
        let id = "glint-test-" + UUID().uuidString
        do {
            try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
        } catch { return .failed }
        for _ in 0..<6 {
            try? await Task.sleep(for: .milliseconds(350))
            if await center.deliveredNotifications().contains(where: { $0.request.identifier == id }) {
                return .delivered
            }
        }
        return .accepted
    }
}
