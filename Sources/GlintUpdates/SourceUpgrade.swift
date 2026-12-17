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

    func installRelease(_ version: ReleaseVersion, signer: ReleaseSigner) throws {
        let fm = FileManager.default
        let parent: URL
        switch self {
        case .source(let app): parent = app.deletingLastPathComponent()
        case .brew: parent = fm.temporaryDirectory
        }
        let work = parent.appendingPathComponent(".glint-" + UUID().uuidString)
        try fm.createDirectory(at: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: work) }
        let repo = work.appendingPathComponent("checkout")
        let commit = try Self.checkout(version, signer: signer, repo: repo,
                                       remote: "https://github.com/Aetherixdevtr/Glint.git")
        guard let next = try? String(contentsOf: repo.appendingPathComponent("Assets/ReleaseKey.pub"),
                                     encoding: .utf8), ReleaseSigner(next) == signer else { throw UpdateFailure.trust }

        switch self {
        case .source(let destination):
            let stage = work.appendingPathComponent("stage")
            try fm.createDirectory(at: stage, withIntermediateDirectories: false)
            try Self.run("/bin/bash", ["script/build_and_run.sh", "--stage", stage.path], in: repo, failure: .build)
            let candidate = stage.appendingPathComponent("Glint.app")
            try Self.validate(candidate, version: version, channel: "source")
            guard ReleaseSigner.installed(in: candidate) == signer else { throw UpdateFailure.trust }
            guard Self.detect(.main) == self else { throw UpdateFailure.location }
            try Self.swap(candidate, destination)
        case .brew(let prefix):
            let brew = prefix.appendingPathComponent("bin/brew").path
            let expected = try Self.output("/bin/bash", ["script/render_formula.sh", version.description, commit],
                                           in: repo, failure: .trust)
            try Self.run(brew, ["update"], in: prefix, failure: .brew)
            let home = prefix.path == "/usr/local" ? prefix.appendingPathComponent("Homebrew") : prefix
            let formula = home.appendingPathComponent("Library/Taps/aetherixdevtr/homebrew-tap/Formula/glint.rb")
            guard !expected.isEmpty, (try? Data(contentsOf: formula)) == expected else { throw UpdateFailure.trust }
            try Self.run(brew, ["upgrade", "--build-from-source", "aetherixdevtr/tap/glint"],
                         in: prefix, failure: .brew)
            let app = prefix.appendingPathComponent("opt/glint/Glint.app")
            try Self.validate(app, version: version, channel: "homebrew")
            guard ReleaseSigner.installed(in: app) == signer else { throw UpdateFailure.trust }
        }
    }
}
