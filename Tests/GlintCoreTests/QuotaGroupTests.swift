import Foundation
import GlintCore
import Testing

@Test func combinedAppsUseOneQuotaSource() {
    #expect(Assistant.groups(for: [.cursor, .grok, .cursor]) == [.grok])
    #expect(Assistant.groups(for: [.chatGPT, .codex]) == [.codex])
    #expect(Assistant.groups(for: Assistant.allCases) == [.claude, .codex, .antigravity, .grok])
    #expect(Assistant.groups(for: []) == [])
    for app in Assistant.allCases {
        #expect(app.quotaSource.members.contains(app))
        #expect(app.groupName == app.quotaSource.groupName)
    }
}

@Test func focusConsentDoesNotGrantAccountAccess() {
    let name = "glint.tests." + UUID().uuidString
    let prefs = UserDefaults(suiteName: name)!
    defer { prefs.removePersistentDomain(forName: name) }
    for app in [Assistant.cursor, .chatGPT] {
        prefs.set(true, forKey: ServicePrivacy.key(app))
        #expect(!ServicePrivacy.permits(app.quotaSource, domain: name))
        #expect(app.usagePage?.scheme == "https")
        #expect(app.usagePage?.query == nil)
    }
}

@Test func everySurfaceUsesOneBrandPerQuota() {
    #expect(Assistant.brands == [.claude, .chatGPT, .antigravity, .grok])
    for app in Assistant.allCases {
        #expect(app.brand.quotaSource == app.quotaSource)
        #expect(!app.groupName.contains("+"))
    }
    #expect(Assistant.codex.groupName == "ChatGPT")
    #expect(Assistant.cursor.groupName == "Grok")
}
