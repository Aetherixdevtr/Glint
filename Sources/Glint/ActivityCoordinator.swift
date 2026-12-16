import Foundation
import GlintCore

/// One listener for the opted-in providers. No scans of windows, terminals or conversations.
@MainActor
final class ActivityCoordinator {
    private var listener: ActivityListener?
    private var timer: Timer?
    private var tasks = Dashboard(selected: .claude, asOf: .now)
    private var enabled = Set<Assistant>()
    private var recent: [Assistant] = []
    var changed: (() -> Void)?

    var foremost: (service: Assistant, state: Activity)? {
        tasks.foremost(preference: recent)
    }

    func status(for service: Assistant) -> (received: Bool, activity: Activity)? {
        guard enabled.contains(service), listener != nil else { return nil }
        return (recent.contains(service), tasks.activity(for: service))
    }

    func synchronize(enabled services: [Assistant]) {
        let permitted = Set(services.filter { ActivityBridge.supports($0) && ServicePrivacy.permitsActivity($0) })
        if permitted != enabled {
            for service in enabled.subtracting(permitted) { tasks.removeTasks(for: service) }
            recent.removeAll { !permitted.contains($0) }
            enabled = permitted
            schedule()
        }
        guard !enabled.isEmpty else { stop(); return }
        guard listener == nil else { return }
        listener = ActivityBridge.listen { [weak self] event in
            DispatchQueue.main.async { self?.accept(event) }
        }
    }

    private func accept(_ event: ActivityEvent) {
        guard enabled.contains(event.service), ServicePrivacy.permitsActivity(event.service) else { return }
        tasks.apply(event)
        recent.removeAll { $0 == event.service }
        recent.insert(event.service, at: 0)
        schedule()
        changed?()
    }

    func wake() {
        tasks.expireTasks()
        schedule()
    }

    private func schedule() {
        timer?.invalidate()
        timer = nil
        guard let next = tasks.nextTaskExpiry else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.wake()
                self?.changed?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        listener?.cancel()
        listener = nil
    }
}
