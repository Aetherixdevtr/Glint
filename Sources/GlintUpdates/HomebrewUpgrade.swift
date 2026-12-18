import Foundation

/// Only the source Formula lives in the Cellar. Casks keep their ZIP updater.
struct HomebrewInstall: Equatable, Sendable {
    static let tap = "aetherixdevtr/tap"
    static let formula = tap + "/glint-source"
    let prefix: URL

    var brew: URL { prefix.appendingPathComponent("bin/brew") }
    var active: URL { prefix.appendingPathComponent("opt/glint-source/Glint.app") }
    var tapDirectory: URL {
        prefix.appendingPathComponent(prefix.path == "/usr/local" ? "Homebrew/Library/Taps" : "Library/Taps")
            .appendingPathComponent("aetherixdevtr/homebrew-tap")
    }

    static func detect(_ app: URL) -> Self? {
        for path in ["/opt/homebrew", "/usr/local"] {
            let install = Self(prefix: URL(fileURLWithPath: path))
            guard install.owns(app), FileManager.default.isExecutableFile(atPath: install.brew.path) else { continue }
            return install
        }
        return nil
    }

    func owns(_ app: URL, revision: String? = nil) -> Bool {
        let keg = app.deletingLastPathComponent()
        guard app.lastPathComponent == "Glint.app",
              keg.deletingLastPathComponent().path == prefix.appendingPathComponent("Cellar/glint-source").path,
              app.path == app.resolvingSymlinksInPath().path,
              active.resolvingSymlinksInPath().path == app.path,
              let data = try? Data(contentsOf: keg.appendingPathComponent("INSTALL_RECEIPT.json")),
              let receipt = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let source = receipt["source"] as? [String: Any],
              source["tap"] as? String == Self.tap else { return false }
        return revision == nil || source["scm_revision"] as? String == revision
    }

    static func recipe(in repo: URL, version: ReleaseVersion, commit: String) throws -> Data {
        let template = try String(contentsOf: repo.appendingPathComponent("Formula/glint-source.rb.in"), encoding: .utf8)
        guard template.contains("@VERSION@"), template.contains("@REVISION@"),
              commit.wholeMatch(of: /[0-9a-f]{40}/) != nil else { throw UpdateFailure.trust }
        return Data(template.replacingOccurrences(of: "@VERSION@", with: version.description)
            .replacingOccurrences(of: "@REVISION@", with: commit).utf8)
    }

    // Refresh only Glint's tap and never overwrite local edits or switch branches.
    func refresh(expected: Data) throws {
        let dir = tapDirectory
        let path = "Formula/glint-source.rb"
        func git(_ args: [String]) throws -> Data {
            try Installation.output("/usr/bin/git", ["-c", "core.hooksPath=/dev/null", "--no-replace-objects"] + args,
                                    in: dir, failure: .formula)
        }
        let origin = String(decoding: try git(["remote", "get-url", "origin"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard ["https://github.com/aetherixdevtr/homebrew-tap", "https://github.com/aetherixdevtr/homebrew-tap.git"].contains(origin),
              try git(["branch", "--show-current"]) == Data("main\n".utf8),
              try git(["status", "--porcelain"]).isEmpty else { throw UpdateFailure.formula }
        _ = try git(["fetch", "--no-tags", "origin", "refs/heads/main"])
        guard try git(["show", "FETCH_HEAD:" + path]) == expected else { throw UpdateFailure.formula }
        _ = try git(["merge", "--ff-only", "--no-edit", "FETCH_HEAD"])
        let file = dir.appendingPathComponent(path)
        guard file.resolvingSymlinksInPath().path == file.path,
              try Data(contentsOf: file) == expected else { throw UpdateFailure.trust }
    }

    func upgrade(_ version: ReleaseVersion, signer: ReleaseSigner,
                 progress: @escaping @MainActor @Sendable (String) -> Void) async throws {
        let fm = FileManager.default
        let parent = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: parent) }
        let repo = parent.appendingPathComponent("release")
        let commit = try Installation.checkout(version, signer: signer, repo: repo,
                                              remote: "https://github.com/Aetherixdevtr/Glint.git")
        let key = try String(contentsOf: repo.appendingPathComponent("Assets/ReleaseKey.pub"), encoding: .utf8)
        guard ReleaseSigner(key) == signer else { throw UpdateFailure.trust }
        await progress("Homebrew paket tanımı imzalı sürümle karşılaştırılıyor…")
        try refresh(expected: Self.recipe(in: repo, version: version, commit: commit))
        guard Installation.detect(.main) == .homebrew(self) else { throw UpdateFailure.location }
        await progress("Homebrew Glint’i derliyor. Bu işlem birkaç dakika sürebilir…")
        try Installation.run(brew.path, ["upgrade", "--formula", Self.formula],
                             in: parent, failure: .brewBuild, homebrew: true)
        await progress("Yeni kurulum doğrulanıyor…")
        let app = active.resolvingSymlinksInPath()
        guard owns(app, revision: commit), ReleaseSigner.installed(in: app) == signer else { throw UpdateFailure.trust }
        try Installation.validate(app, version: version, channel: "source")
    }
}
