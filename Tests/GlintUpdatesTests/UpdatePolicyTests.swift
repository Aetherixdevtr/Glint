import Foundation
import Testing
@testable import GlintUpdates

@Test func acceptsOnlyCanonicalStableReleaseTags() throws {
    for tag in ["", "0.2.1", "v0.2", "v0.2.1-beta", "v01.2.3", "v1.-2.0", "v0.2.3/other", "v1.2.3\n"] {
        #expect(GitHubRelease(tag_name: tag, draft: false, prerelease: false).version == nil)
    }
    #expect(GitHubRelease(tag_name: "v1.0.0", draft: true, prerelease: false).version == nil)
    #expect(GitHubRelease(tag_name: "v1.0.0", draft: false, prerelease: true).version == nil)
    let a = try #require(ReleaseVersion("0.9.9"))
    let b = try #require(ReleaseVersion("0.10.0"))
    #expect(a < b)
    #expect(!(a < a))
    let data = Data(#"{"tag_name":"v0.10.0","prerelease":false,"draft":false}"#.utf8)
    #expect(try JSONDecoder().decode(GitHubRelease.self, from: data).version == b)
}

@Test func installChannelRequiresExpectedLocation() {
    let home = URL(fileURLWithPath: "/Users/test")
    let app = home.appendingPathComponent("Applications/Glint.app")
    #expect(Installation.detect(channel: "source", app: app, home: home) == .source(app))
    #expect(Installation.detect(channel: "homebrew", app: app, home: home) == nil)
    #expect(Installation.detect(channel: "source", app: home, home: home) == nil)
    #expect(Installation.detect(channel: "unknown", app: app, home: home) == nil)
}

@Test func atomicSwapPreservesLiveCopyOnFailure() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: root) }
    let live = root.appendingPathComponent("live")
    let staged = root.appendingPathComponent("stage")
    try Data([1]).write(to: live)
    #expect(throws: UpdateFailure.self) { try Installation.swap(staged, live) }
    #expect(try Data(contentsOf: live) == Data([1]))
    try fm.createSymbolicLink(at: staged, withDestinationURL: live)
    #expect(throws: UpdateFailure.self) { try Installation.swap(staged, live) }
    try fm.removeItem(at: staged)
    try Data([2]).write(to: staged)
    try Installation.swap(staged, live)
    #expect(try Data(contentsOf: live) == Data([2]))
    #expect(try Data(contentsOf: staged) == Data([1]))
}

@Test func rejectsWrongBundleAndNonExecutable() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let app = root.appendingPathComponent("Glint.app")
    let bin = app.appendingPathComponent("Contents/MacOS/Glint")
    try fm.createDirectory(at: bin.deletingLastPathComponent(), withIntermediateDirectories: true)
    let version = try #require(ReleaseVersion("0.2.1"))
    #expect(throws: UpdateFailure.self) { try Installation.validate(app, version: version, channel: "source") }
    try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: bin)
    let fields = ["CFBundleIdentifier": "different", "CFBundleExecutable": "Glint",
                  "GlintInstallChannel": "source", "CFBundleShortVersionString": "0.2.1"]
    try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
        .write(to: app.appendingPathComponent("Contents/Info.plist"))
    #expect(throws: UpdateFailure.self) { try Installation.validate(app, version: version, channel: "source") }
}
