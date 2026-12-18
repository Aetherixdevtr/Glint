import Foundation
import Testing
@testable import GlintUpdates

@Test func formulaRequiresActiveKegAndExpectedTap() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let brew = HomebrewInstall(prefix: root)
    let keg = root.appendingPathComponent("Cellar/glint-source/0.2.1")
    let app = keg.appendingPathComponent("Glint.app")
    try fm.createDirectory(at: app, withIntermediateDirectories: true)
    try fm.createDirectory(at: root.appendingPathComponent("opt"), withIntermediateDirectories: true)
    func receipt(_ tap: String) throws {
        let json = ["source": ["tap": tap, "scm_revision": "abc"]]
        try JSONSerialization.data(withJSONObject: json).write(to: keg.appendingPathComponent("INSTALL_RECEIPT.json"))
    }
    try receipt(HomebrewInstall.tap)
    #expect(!brew.owns(app))
    try fm.createSymbolicLink(at: root.appendingPathComponent("opt/glint-source"), withDestinationURL: keg)
    #expect(brew.owns(app, revision: "abc"))
    #expect(!brew.owns(app, revision: "def"))
    try receipt("other/tap")
    #expect(!brew.owns(app))
    #expect(!brew.owns(root.appendingPathComponent("Applications/Glint.app")))
}

@Test func signedRecipeIncludesExactVersionAndRevision() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    try fm.createDirectory(at: root.appendingPathComponent("Formula"), withIntermediateDirectories: true)
    let file = root.appendingPathComponent("Formula/glint-source.rb.in")
    try Data("v@VERSION@ @REVISION@".utf8).write(to: file)
    let version = ReleaseVersion("0.2.1")!
    let commit = String(repeating: "f", count: 40)
    #expect(try HomebrewInstall.recipe(in: root, version: version, commit: commit) == Data("v0.2.1 \(commit)".utf8))
    #expect(throws: UpdateFailure.self) { try HomebrewInstall.recipe(in: root, version: version, commit: "HEAD") }
    try Data("changed".utf8).write(to: file)
    #expect(throws: UpdateFailure.self) { try HomebrewInstall.recipe(in: root, version: version, commit: commit) }
}

@MainActor @Test func homebrewRestartsOnlyAfterSuccessfulUpgrade() async throws {
    let suite = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let brew = HomebrewInstall(prefix: URL(fileURLWithPath: "/test"))
    var attempts = 0
    var restarts = 0
    let controller = UpdateController(version: "0.2.0", installation: .homebrew(brew), defaults: defaults,
                                      latest: { ReleaseVersion("0.2.1")! }, upgrade: { _ in
        attempts += 1
        if attempts == 1 { throw UpdateFailure.formula }
    })
    controller.relaunch = { url in
        #expect(url.path == brew.active.path)
        restarts += 1
    }
    func wait() async throws {
        for _ in 0..<200 where controller.busy { try await Task.sleep(for: .milliseconds(5)) }
        try #require(!controller.busy)
    }
    controller.check()
    try await wait()
    #expect(controller.usesHomebrew && controller.canInstall && attempts == 0)
    controller.install()
    try await wait()
    #expect(restarts == 0 && controller.canInstall)
    controller.install()
    controller.install()
    try await wait()
    #expect(restarts == 1 && controller.installed && attempts == 2)
}
