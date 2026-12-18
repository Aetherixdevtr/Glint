import Foundation
import Testing
@testable import GlintUpdates

@MainActor
private func waitForCompletion(_ controller: UpdateController) async throws {
    for _ in 0..<200 where controller.busy { try await Task.sleep(for: .milliseconds(5)) }
    try #require(!controller.busy)
}

@MainActor @Test func updateNeedsConsentAndCanRetryAfterFailure() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let next = try #require(ReleaseVersion("0.2.1"))
    var attempts = 0
    var checks = 0
    let controller = UpdateController(version: "0.2.0", installation: nil, defaults: defaults, latest: {
        checks += 1
        if checks == 1 { throw URLError(.notConnectedToInternet) }
        return next
    }, upgrade: { version in
        #expect(version == next)
        attempts += 1
        if attempts == 1 { throw UpdateFailure.replace }
    })
    #expect(!controller.automaticChecks)
    controller.check()
    controller.check()
    try await waitForCompletion(controller)
    #expect(checks == 1 && controller.notes == nil)
    #expect(controller.status.contains("erişilemedi"))
    controller.check()
    try await waitForCompletion(controller)
    #expect(controller.canInstall && attempts == 0)
    #expect(controller.notes?.lastPathComponent == "v0.2.1")
    controller.install()
    controller.install()
    try await waitForCompletion(controller)
    #expect(attempts == 1 && controller.canInstall && !controller.installed)
    controller.install()
    try await waitForCompletion(controller)
    #expect(attempts == 2 && controller.installed && !controller.canInstall)
}

@MainActor @Test func unsignedBuildCanOnlyShowNotes() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let controller = UpdateController(version: "0.2.0", installation: nil, defaults: defaults,
                                      latest: { ReleaseVersion("0.2.1")! }, upgrade: nil)
    controller.check()
    try await waitForCompletion(controller)
    controller.install()
    #expect(controller.notes != nil && !controller.canInstall && !controller.busy && !controller.installed)
}

@MainActor @Test func diskFullKeepsOfferAndAllowsRetry() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let next = try #require(ReleaseVersion("0.2.1"))
    let full = POSIXError(.ENOSPC)
    #expect(UpdateFailure.reporting(full, fallback: .fetch) == .diskFull)
    #expect(UpdateFailure.reporting(NSError(domain: NSCocoaErrorDomain, code: 512,
                                          userInfo: [NSUnderlyingErrorKey: full]), fallback: .fetch) == .diskFull)
    #expect(UpdateFailure.reporting(URLError(.networkConnectionLost), fallback: .fetch) == .fetch)
    var attempts = 0
    let controller = UpdateController(version: "0.2.0", installation: nil, defaults: defaults,
                                      latest: { next }, upgrade: { _ in
        attempts += 1
        if attempts == 1 { throw CocoaError(.fileWriteOutOfSpace) }
    })
    controller.check()
    try await waitForCompletion(controller)
    controller.install()
    try await waitForCompletion(controller)
    #expect(controller.status == UpdateFailure.diskFull.localizedDescription)
    #expect(controller.canInstall && !controller.installed)
    controller.install()
    try await waitForCompletion(controller)
    #expect(attempts == 2 && controller.installed)
}
