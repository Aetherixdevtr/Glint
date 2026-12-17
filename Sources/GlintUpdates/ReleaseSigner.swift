import Foundation

/// Only the currently installed application's public key can authorize a release.
struct ReleaseSigner: Sendable, Equatable {
    private let key: String

    init?(_ publicKey: String) {
        let parts = publicKey.split(whereSeparator: { $0.isWhitespace })
        guard parts.count >= 2, parts[0] == "ssh-ed25519",
              let blob = Data(base64Encoded: String(parts[1])),
              blob.count == 51,
              blob.starts(with: [0,0,0,11] + Array("ssh-ed25519".utf8) + [0,0,0,32]),
              blob.suffix(32).contains(where: { $0 != 0 }) else { return nil }
        key = "ssh-ed25519 " + blob.base64EncodedString()
    }

    static func installed(in app: URL) -> Self? {
        let url = app.appendingPathComponent("Contents/Resources/ReleaseKey.pub")
        guard let value = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return Self(value)
    }

    /// The signed tag name must match the requested release, even if a remote
    /// aliases an old, correctly signed tag under a new ref. Never build a ref.
    func verify(_ version: ReleaseVersion, in repo: URL) throws -> String {
        let allowed = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("glint namespaces=\"git\" \(key)\n".utf8).write(to: allowed, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: allowed) }
        let tag = "v\(version)"
        let output = try Installation.output("/usr/bin/git", [
            "--no-replace-objects",
            "-c", "gpg.ssh.allowedSignersFile=" + allowed.path,
            "-c", "gpg.ssh.program=/usr/bin/ssh-keygen",
            "-c", "gpg.openpgp.program=/usr/bin/false",
            "-c", "gpg.x509.program=/usr/bin/false",
            "-c", "gpg.minTrustLevel=fully",
            "verify-tag", "--format=%(tag) %(*objecttype) %(*objectname)", "refs/tags/" + tag
        ], in: repo, failure: .trust)
        let commit = String(decoding: output.suffix(41).prefix(40), as: UTF8.self)
        guard commit.wholeMatch(of: /[0-9a-f]{40}/) != nil,
              output == Data("\(tag) commit \(commit)\n".utf8) else { throw UpdateFailure.trust }
        return commit
    }
}

extension ReleaseSigner {
    func verifyArchive(_ archive: URL, signature: URL) throws {
        let folder = archive.deletingLastPathComponent()
        let allowed = folder.appendingPathComponent(UUID().uuidString)
        try Data("glint namespaces=\"glint-archive\" \(key)\n".utf8).write(to: allowed, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: allowed) }
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        try Installation.run("/usr/bin/ssh-keygen", [
            "-Y", "verify", "-f", allowed.path, "-I", "glint", "-n", "glint-archive", "-s", signature.path
        ], in: folder, failure: .trust, stdin: input)
    }
}
