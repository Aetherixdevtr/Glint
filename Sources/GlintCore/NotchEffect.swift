import Foundation

/// Persist stable identifiers independently of the display names.
public enum NotchEffect: String, CaseIterable, Sendable {
    case aurora, glass, wave, particles, neon, breathing, orb, rain, smoke, edge

    public var title: String {
        switch self {
        case .aurora: "Aurora"
        case .glass: "Liquid Glass"
        case .wave: "Energy Wave"
        case .particles: "Particle Flow"
        case .neon: "Neon Border"
        case .breathing: "Breathing Glow"
        case .orb: "AI Orb"
        case .rain: "Digital Rain"
        case .smoke: "Duman"
        case .edge: "Kenar ışığı"
        }
    }

    private static let key = "compactNotchEffect"

    public static func load(from defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: key).flatMap(Self.init(rawValue:)) ?? .aurora
    }

    public func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.key)
    }
}
