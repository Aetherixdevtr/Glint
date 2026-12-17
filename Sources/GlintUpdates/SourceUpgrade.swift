import Foundation

extension Installation {
    typealias ReleaseVerifier = @Sendable (String, URL) throws -> Void
    // Do not enable automatic source installation before the maintainer sets a trust policy.
    static let releaseVerifier: ReleaseVerifier? = nil

    static func sourceUpgrade(_ destination: URL, version: ReleaseVersion, verify: ReleaseVerifier) throws {
        let fm = FileManager.default
        let work = destination.deletingLastPathComponent().appendingPathComponent(".glint-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let repo = work.appendingPathComponent("checkout")
        let stage = work.appendingPathComponent("stage")
        try fm.createDirectory(at: stage, withIntermediateDirectories: false)
        let tag = "v" + version.description
        try run("/usr/bin/git", ["clone", "--no-checkout", "--depth=1", "--single-branch", "--branch", tag,
                                  "https://github.com/Aetherixdevtr/Glint.git", repo.path], in: work, failure: .fetch)
        try verify(tag, repo)
        try run("/usr/bin/git", ["checkout", "--detach", "refs/tags/" + tag], in: repo, failure: .fetch)
        try run("/bin/bash", ["script/build_and_run.sh", "--stage", stage.path], in: repo, failure: .build)
        let candidate = stage.appendingPathComponent("Glint.app")
        try validate(candidate, version: version, channel: "source")
        guard detect(.main) == .source(destination) else { throw UpdateFailure.location }
        try swap(candidate, destination)
    }
}
