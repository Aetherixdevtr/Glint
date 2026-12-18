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

@Test func assetURLAllowsOnlyTrustedHTTPSHosts() throws {
    let allowed = [
        "https://github.com/Aetherixdevtr/Glint/releases/download/v0.2.0/Glint-0.2.0.zip",
        "https://release-assets.githubusercontent.com/github-production-release-asset/123?sig=abc",
        "https://objects.githubusercontent.com/github-production-release-asset-2e65be/456"
    ]
    for raw in allowed {
        let url = try #require(URL(string: raw))
        #expect(Installation.isAssetURL(url))
    }

    #expect(!Installation.isAssetURL(nil))
    let rejected = [
        "http://github.com/Aetherixdevtr/Glint/releases/download/v0.2.0/Glint-0.2.0.zip",
        "file:///Applications/Glint.app",
        "ftp://github.com/Glint.zip",
        "https://user@github.com/Glint.zip",
        "https://user:pass@github.com/Glint.zip",
        "https://github.com:443/Glint.zip",
        "https://objects.githubusercontent.com:8443/asset",
        "https://raw.githubusercontent.com/Aetherixdevtr/Glint/main/Glint.zip",
        "https://api.github.com/repos/Aetherixdevtr/Glint/releases/latest",
        "https://sub.github.com/Glint.zip",
        "https://evil-github.com/Glint.zip",
        "https://github.com.evil.example/Glint.zip",
        "https://example.com/Glint.zip",
        "https:///Glint.zip"
    ]
    for raw in rejected {
        let url = try #require(URL(string: raw))
        #expect(!Installation.isAssetURL(url))
    }
}

@Test func binaryInstallLocationAllowsOnlyApplicationsFolders() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let home = root.appendingPathComponent("home")
    let userApp = home.appendingPathComponent("Applications/Glint.app")
    try fm.createDirectory(at: userApp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    // The host may have a live Homebrew symlink at /Applications/Glint.app.
    let system = root.appendingPathComponent("Applications")
    let systemApp = system.appendingPathComponent("Glint.app")
    try fm.createDirectory(at: systemApp, withIntermediateDirectories: true)
    #expect(Installation.detect(channel: "binary", app: systemApp, home: home, systemApplications: system) == .binary(systemApp))
    #expect(Installation.detect(channel: "binary", app: userApp, home: home) == .binary(userApp))

    let disallowedApps = [
        home.appendingPathComponent("Downloads/Glint.app"),
        home.appendingPathComponent("Desktop/Glint.app"),
        home.appendingPathComponent("Applications/Other.app"),
        home.appendingPathComponent("Applications/Sub/Glint.app"),
        URL(fileURLWithPath: "/Applications/Other.app"),
        URL(fileURLWithPath: "/Applications/Sub/Glint.app"),
        URL(fileURLWithPath: "/tmp/Glint.app"),
        home
    ]
    for app in disallowedApps {
        #expect(Installation.detect(channel: "binary", app: app, home: home) == nil)
    }

    #expect(Installation.detect(channel: "source", app: systemApp, home: home, systemApplications: system) == nil)
    #expect(Installation.detect(channel: "homebrew", app: systemApp, home: home, systemApplications: system) == nil)
}

@Test func binaryDetectionAndSwapRejectSymlinks() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
    let home = root.appendingPathComponent("home")
    let apps = home.appendingPathComponent("Applications")
    let realApp = apps.appendingPathComponent("Glint.app")
    try fm.createDirectory(at: realApp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: root) }

    #expect(Installation.detect(channel: "binary", app: realApp, home: home) == .binary(realApp))

    // A symlink outside ~/Applications pointing to ~/Applications/Glint.app must be rejected.
    let alias = root.appendingPathComponent("Alias.app")
    try fm.createSymbolicLink(at: alias, withDestinationURL: realApp)
    #expect(Installation.detect(channel: "binary", app: alias, home: home) == nil)

    // A symlink at ~/Applications/Glint.app pointing elsewhere must be rejected.
    let externalApp = root.appendingPathComponent("External.app")
    try fm.createDirectory(at: externalApp, withIntermediateDirectories: true)
    try fm.removeItem(at: realApp)
    try fm.createSymbolicLink(at: realApp, withDestinationURL: externalApp)
    #expect(Installation.detect(channel: "binary", app: realApp, home: home) == nil)

    // A symlinked parent Applications directory must also be rejected.
    let realApps = root.appendingPathComponent("RealApps")
    try fm.createDirectory(at: realApps.appendingPathComponent("Glint.app"), withIntermediateDirectories: true)
    let linkedHome = root.appendingPathComponent("linked-home")
    try fm.createDirectory(at: linkedHome, withIntermediateDirectories: true)
    let linkedApps = linkedHome.appendingPathComponent("Applications")
    try fm.createSymbolicLink(at: linkedApps, withDestinationURL: realApps)
    let appViaLinkedParent = linkedApps.appendingPathComponent("Glint.app")
    #expect(Installation.detect(channel: "binary", app: appViaLinkedParent, home: linkedHome) == nil)

    // Atomic swap must also reject a symlink destination without altering target or candidate.
    let realTarget = root.appendingPathComponent("real-target")
    let linkedDestination = root.appendingPathComponent("linked-destination")
    let candidate = root.appendingPathComponent("candidate")
    try Data([1]).write(to: realTarget)
    try Data([2]).write(to: candidate)
    try fm.createSymbolicLink(at: linkedDestination, withDestinationURL: realTarget)
    #expect(throws: UpdateFailure.self) { try Installation.swap(candidate, linkedDestination) }
    #expect(try Data(contentsOf: realTarget) == Data([1]))
    #expect(try Data(contentsOf: candidate) == Data([2]))
}

@Test func releaseMetadataIsBoundedEvenWithoutContentLength() async throws {
    let payload = Data(#"{"tag_name":"v0.2.1","draft":false,"prerelease":false}"#.utf8)
    let actual = try await GitHubRelease.readVersion(payload.asyncBytes, length: -1)
    #expect(actual == ReleaseVersion("0.2.1"))
    for length: Int64 in [-1, Int64(GitHubRelease.metadataLimit + 1)] {
        do {
            _ = try await GitHubRelease.readVersion(
                Data(repeating: 32, count: GitHubRelease.metadataLimit + 1).asyncBytes, length: length)
            Issue.record("Oversized response accepted")
        } catch let error as URLError {
            #expect(error.code == .dataLengthExceedsMaximum)
        }
    }
}

private struct TestBytes: AsyncSequence, AsyncIteratorProtocol {
    let data: Data
    var index = 0
    func makeAsyncIterator() -> Self { self }
    mutating func next() async -> UInt8? {
        guard index < data.count else { return nil }
        defer { index += 1 }
        return data[index]
    }
}

private extension Data {
    var asyncBytes: TestBytes { TestBytes(data: self) }
}
