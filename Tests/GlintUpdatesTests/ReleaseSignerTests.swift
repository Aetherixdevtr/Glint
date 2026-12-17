import Foundation
import Testing
@testable import GlintUpdates

@Test func signedReleaseRequiresPinnedKeyVersionAndCommit() throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("Glint signing " + UUID().uuidString)
    try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: root) }
    let repo = root.appendingPathComponent("origin")
    try fm.createDirectory(at: repo, withIntermediateDirectories: false)
    func git(_ args: String...) throws {
        try Installation.run("/usr/bin/git", ["-c", "user.name=Glint Test", "-c", "user.email=test@example.invalid",
            "-c", "gpg.format=ssh", "-c", "user.signingKey=" + root.appendingPathComponent("key").path] + args,
            in: repo, failure: .fetch)
    }
    func key(_ name: String) throws -> ReleaseSigner {
        try Installation.run("/usr/bin/ssh-keygen", ["-q", "-t", "ed25519", "-N", "", "-C", "fixture", "-f", name],
                             in: root, failure: .trust)
        let value = try String(contentsOf: root.appendingPathComponent(name + ".pub"), encoding: .utf8)
        return try #require(ReleaseSigner(value))
    }
    let trusted = try key("key")
    let other = try key("other")
    #expect(ReleaseSigner("ssh-ed25519 AAAA") == nil)
    #expect(ReleaseSigner("ssh-rsa invalid") == nil)
    let version = try #require(ReleaseVersion("0.2.1"))
    let replay = try #require(ReleaseVersion("0.2.2"))
    try git("init", "-q")
    let file = repo.appendingPathComponent("marker")
    try Data("original".utf8).write(to: file)
    try git("add", "marker")
    try git("commit", "-qm", "fixture")
    try git("tag", "-s", "v0.2.1", "-m", "signed")
    let commit = try trusted.verify(version, in: repo)
    #expect(commit.count == 40)
    #expect(throws: UpdateFailure.self) { try other.verify(version, in: repo) }

    let copy = root.appendingPathComponent("clone")
    let remote = repo.absoluteString
    let built = try Installation.checkout(version, signer: trusted, repo: copy, remote: remote)
    #expect(built == commit)
    #expect(try Data(contentsOf: copy.appendingPathComponent("marker")) == Data("original".utf8))

    // Rename a valid signed tag without changing the signed tag object.
    try git("update-ref", "refs/tags/v0.2.2", "refs/tags/v0.2.1")
    #expect(throws: UpdateFailure.self) { try trusted.verify(replay, in: repo) }
    try git("tag", "-f", "-a", "v0.2.2", "-m", "unsigned")
    #expect(throws: UpdateFailure.self) { try trusted.verify(replay, in: repo) }
    try git("tag", "-f", "v0.2.2", "HEAD")
    #expect(throws: UpdateFailure.self) { try trusted.verify(replay, in: repo) }

    // Attach the original signature to a different commit, preserving the version.
    try git("commit", "--allow-empty", "-qm", "changed")
    func output(_ args: [String]) throws -> String {
        let bytes = try Installation.output("/usr/bin/git", args, in: repo, failure: .fetch)
        return String(decoding: bytes, as: UTF8.self)
    }
    let tag = try output(["cat-file", "tag", "v0.2.1"])
    let head = try output(["rev-parse", "HEAD"]).trimmingCharacters(in: .newlines)
    let forged = tag.replacingOccurrences(of: commit, with: head)
    try Data(forged.utf8).write(to: repo.appendingPathComponent("forged"))
    let oid = try output(["hash-object", "-t", "tag", "-w", "forged"]).trimmingCharacters(in: .newlines)
    try git("update-ref", "refs/tags/v0.2.1", oid)
    #expect(throws: UpdateFailure.self) { try trusted.verify(version, in: repo) }
    let rejected = root.appendingPathComponent("rejected")
    #expect(throws: UpdateFailure.self) {
        try Installation.checkout(version, signer: trusted, repo: rejected, remote: remote)
    }
    #expect(!fm.fileExists(atPath: rejected.appendingPathComponent("marker").path))
}
