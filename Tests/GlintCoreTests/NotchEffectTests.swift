import Foundation
import Testing
import GlintCore

@Test func allTenEffectsHaveDistinctTitlesAndPersist() throws {
    let suite = "glint-test-" + UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    #expect(NotchEffect.load(from: defaults) == .aurora)
    #expect(NotchEffect.allCases.count == 10)
    #expect(Set(NotchEffect.allCases.map(\.title)).count == 10)
    for effect in NotchEffect.allCases {
        effect.save(to: defaults)
        #expect(NotchEffect.load(from: defaults) == effect)
    }
    defaults.set("removed-effect", forKey: "compactNotchEffect")
    #expect(NotchEffect.load(from: defaults) == .aurora)
}
