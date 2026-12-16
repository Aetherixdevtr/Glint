import UserNotifications
import Foundation
import GlintCore

enum GlintNotifications {
    static func message(_ event: LimitEvent, percent: Int) -> String {
        event == .exhausted ? "Kullanım limitin doldu." : "Kotan yenilendi. %\(percent) kullanım hakkın var."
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
