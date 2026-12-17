import Foundation

extension Installation {
    // Checkout only the authenticated commit. Never touch a user's working tree.
    static func checkout(_ version: ReleaseVersion, signer: ReleaseSigner,
                         repo: URL, remote: String) throws -> String {
        try run("/usr/bin/git", ["-c", "fetch.fsckObjects=true", "clone", "--no-checkout",
                                 "--depth=1", "--single-branch", "--branch", "v\(version)",
                                 remote, repo.lastPathComponent],
                in: repo.deletingLastPathComponent(), failure: .fetch)
        let commit = try signer.verify(version, in: repo)
        try run("/usr/bin/git", ["--no-replace-objects", "checkout", "--detach", commit],
                in: repo, failure: .fetch)
        return commit
    }

    static func installSource(_ version: ReleaseVersion, signer: ReleaseSigner, destination: URL) throws {
        let fm = FileManager.default
        let parent = destination.deletingLastPathComponent()
        let work = parent.appendingPathComponent(".glint-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let repo = work.appendingPathComponent("checkout")
        _ = try Self.checkout(version, signer: signer, repo: repo,
                                       remote: "https://github.com/Aetherixdevtr/Glint.git")
        guard let next = try? String(contentsOf: repo.appendingPathComponent("Assets/ReleaseKey.pub"),
                                     encoding: .utf8), ReleaseSigner(next) == signer else { throw UpdateFailure.trust }

        let stage = work.appendingPathComponent("stage")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        try Self.run("/bin/bash", ["script/build_and_run.sh", "--stage", stage.path], in: repo, failure: .build)
        let candidate = stage.appendingPathComponent("Glint.app")
        try Self.validate(candidate, version: version, channel: "source")
        guard ReleaseSigner.installed(in: candidate) == signer else { throw UpdateFailure.trust }
        guard Self.detect(.main) == .source(destination) else { throw UpdateFailure.location }
        try Self.replaceIfNewer(candidate, destination: destination, version: version, channel: "source", signer: signer)
    }
}
