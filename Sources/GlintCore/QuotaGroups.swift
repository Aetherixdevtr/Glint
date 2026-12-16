import Foundation

extension Assistant {
    /// Focus, permission and quota ownership are independent of the displayed logo.
    public var quotaSource: Assistant {
        switch self {
        case .chatGPT: .codex
        case .cursor: .grok
        default: self
        }
    }

    public static let quotaSources: [Assistant] = [.claude, .codex, .antigravity, .grok]

    public var members: [Assistant] {
        Self.allCases.filter { $0.quotaSource == quotaSource }
    }

    public var brand: Assistant {
        quotaSource == .codex ? .chatGPT : quotaSource
    }

    public var groupName: String { brand.rawValue }
    public static let brands = quotaSources.map(\.brand)

    public static func groups(for apps: [Assistant]) -> [Assistant] {
        let sources = Set(apps.map(\.quotaSource))
        return quotaSources.filter(sources.contains)
    }

    public var usagePage: URL? {
        switch quotaSource {
        case .codex: URL(string: "https://chatgpt.com/codex/settings/usage")
        case .grok: URL(string: "https://cursor.com/dashboard/usage")
        case .claude: URL(string: "https://claude.ai/settings/usage")
        default: nil
        }
    }
}
