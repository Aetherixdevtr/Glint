import Foundation

public enum Assistant: String, CaseIterable, Sendable {
    case claude = "Claude", codex = "Codex", chatGPT = "ChatGPT"
    case antigravity = "Antigravity", cursor = "Cursor", grok = "Grok"
}

public enum Activity: String, Sendable {
    case idle = "Boşta", working = "Çalışıyor", waiting = "İzin bekliyor", done = "Tamamlandı", failed = "Hata"

    public var isTransient: Bool { self == .done || self == .failed }
}

public struct Dashboard {
    private enum TaskID: Hashable {
        case preview(String)
        case hook(session: Data, task: Data?, agent: Bool)
    }

    private struct TaskKey: Hashable {
        let assistant: Assistant
        let id: TaskID
    }

    private struct TaskState {
        let activity: Activity
        let expires: Date?
    }

    public var selected: Assistant
    public let asOf: Date
    private var tasks: [TaskKey: TaskState] = [:]

    public init(selected: Assistant, asOf: Date) {
        self.selected = selected
        self.asOf = asOf
    }

    public mutating func update(id: String, assistant: Assistant, activity: Activity) {
        let key = TaskKey(assistant: assistant, id: .preview(id))
        tasks[key] = activity == .idle ? nil : TaskState(activity: activity, expires: nil)
    }

    public mutating func apply(_ event: ActivityEvent, at date: Date = .now) {
        expireTasks(at: date)
        guard let key = taskKey(for: event) else { return }
        let current = tasks[key]?.activity

        switch event.kind {
        case .started:
            setTask(key, to: .working, at: date)
        case .waiting:
            guard current?.isTransient != true else { return }
            setTask(key, to: .waiting, at: date)
        case .resumed:
            guard current == .working || current == .waiting else { return }
            setTask(key, to: .working, at: date)
        case .done:
            setTask(key, to: .done, at: date)
        case .failed:
            setTask(key, to: .failed, at: date)
        case .cancelled:
            if current?.isTransient != true { tasks[key] = nil }
        case .sessionEnded, .sessionDone, .sessionFailed:
            let matching = tasks.keys.filter { key in
                guard key.assistant == event.service,
                      case let .hook(session, _, _) = key.id, session == event.session else { return false }
                return tasks[key]?.activity.isTransient == false
            }
            for key in matching { tasks[key] = nil }
            if !matching.isEmpty {
                if event.kind == .sessionDone { setTask(key, to: .done, at: date) }
                if event.kind == .sessionFailed { setTask(key, to: .failed, at: date) }
            }
        }
    }

    private mutating func taskKey(for event: ActivityEvent) -> TaskKey? {
        let key = TaskKey(assistant: event.service, id: .hook(session: event.session, task: event.task, agent: event.isAgent))
        switch event.kind {
        case .started, .sessionEnded, .sessionDone, .sessionFailed:
            return key
        case .waiting, .resumed, .done, .failed, .cancelled:
            break
        }
        guard tasks[key] == nil, !event.isAgent else { return key }
        let activeTurns = tasks.keys.filter { candidate in
            guard candidate.assistant == event.service,
                  case let .hook(session, _, agent) = candidate.id, session == event.session, !agent else { return false }
            return tasks[candidate]?.activity.isTransient == false
        }
        // Older hooks can omit the turn ID. Associate only an unambiguous active turn.
        if event.task == nil {
            if activeTurns.count > 1 { return nil }
            return activeTurns.first ?? key
        }
        let legacy = TaskKey(assistant: event.service, id: .hook(session: event.session, task: nil, agent: false))
        if activeTurns == [legacy] { tasks[key] = tasks.removeValue(forKey: legacy) }
        return key
    }

    private mutating func setTask(_ key: TaskKey, to activity: Activity, at date: Date) {
        guard tasks[key] != nil || tasks.count < 256 else { return }
        let lifetime: TimeInterval = activity.isTransient ? 3 : 60 * 60
        tasks[key] = TaskState(activity: activity, expires: date.addingTimeInterval(lifetime))
    }

    public mutating func removeTasks(for assistant: Assistant) {
        tasks = tasks.filter { $0.key.assistant != assistant }
    }

    public mutating func expireTasks(at date: Date = .now) {
        tasks = tasks.filter { _, task in task.expires.map { $0 > date } ?? true }
    }

    public var nextTaskExpiry: Date? { tasks.values.compactMap(\.expires).min() }

    public func activity(for assistant: Assistant) -> Activity {
        let matches = tasks.filter { $0.key.assistant == assistant }.values.map(\.activity)
        return [.waiting, .working, .failed, .done].first(where: matches.contains) ?? .idle
    }

    public var active: [Assistant] {
        [.waiting, .working].flatMap { state in
            Assistant.allCases.filter { activity(for: $0) == state }
        }
    }
}
