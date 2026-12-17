import Darwin
import Foundation

enum UpdateFailure: LocalizedError {
    case location, fetch, trust, build, invalid, replace, brew

    var errorDescription: String? {
        switch self {
        case .location: "Kurulum konumu değişti. Glint’i yeniden aç."
        case .fetch: "Sürüm indirilemedi. Ağ bağlantını ve Git kurulumunu kontrol et."
        case .trust: "Sürüm doğrulanamadı. Yeni kaynak kodu çalıştırılmadı."
        case .build: "Derleme başarısız. Xcode kurulumunu ve boş alanı kontrol et."
        case .invalid: "Derlenen uygulamanın kimliği, sürümü veya yerel imzası geçersiz."
        case .replace: "Uygulama değiştirilemedi. Klasör izinlerini kontrol et."
        case .brew: "Homebrew güncellemesi doğrulanamadı. Terminal’de brew upgrade aetherixdevtr/tap/glint komutunu kontrol et."
        }
    }
}

enum Installation: Sendable, Equatable {
    case source(URL)
    case brew(URL)

    var supportsUpgrade: Bool {
        switch self {
        case .source: return Self.releaseVerifier != nil
        case .brew: return true
        }
    }

    var title: String {
        switch self {
        case .source: "Kaynak kod"
        case .brew: "Homebrew"
        }
    }

    static func detect(_ bundle: Bundle) -> Self? {
        guard bundle.bundleIdentifier == "com.cetinhasan.Glint.macOS",
              let channel = bundle.infoDictionary?["GlintInstallChannel"] as? String else { return nil }
        return detect(channel: channel, app: bundle.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    static func detect(channel: String, app: URL, home: URL) -> Self? {
        let actual = app.resolvingSymlinksInPath()
        if channel == "source", actual.path == home.appendingPathComponent("Applications/Glint.app").path {
            return .source(actual)
        }
        if channel == "homebrew" {
            for path in ["/opt/homebrew", "/usr/local"] {
                let prefix = URL(fileURLWithPath: path)
                let stable = prefix.appendingPathComponent("opt/glint/Glint.app")
                if actual.path.hasPrefix(path + "/Cellar/glint/"),
                   stable.resolvingSymlinksInPath().path == actual.path { return .brew(prefix) }
            }
        }
        return nil
    }

    // No shell interpolation. Keep inherited service tokens and Git overrides out of child processes.
    static func run(_ tool: String, _ args: [String], in folder: URL, failure: UpdateFailure) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = args
        process.currentDirectoryURL = folder
        process.environment = [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin",
            "HOME": FileManager.default.homeDirectoryForCurrentUser.path,
            "TMPDIR": FileManager.default.temporaryDirectory.path,
            "LANG": "en_US.UTF-8", "GIT_TERMINAL_PROMPT": "0",
            "GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1",
            "HOMEBREW_NO_ANALYTICS": "1", "HOMEBREW_NO_INSTALL_CLEANUP": "1"
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw failure }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw failure }
    }

    func upgrade(to version: ReleaseVersion) async throws {
        try await Task.detached(priority: .utility) {
            guard Self.detect(.main) == self else { throw UpdateFailure.location }
            switch self {
            case .brew(let prefix):
                try Self.run(prefix.appendingPathComponent("bin/brew").path,
                             ["upgrade", "aetherixdevtr/tap/glint"], in: prefix, failure: .brew)
                let app = prefix.appendingPathComponent("opt/glint/Glint.app")
                try Self.validate(app, version: version, channel: "homebrew")
            case .source(let destination):
                guard let verify = Self.releaseVerifier else { throw UpdateFailure.trust }
                try Self.sourceUpgrade(destination, version: version, verify: verify)
            }
        }.value
    }

    static func validate(_ app: URL, version: ReleaseVersion, channel: String) throws {
        let executable = app.appendingPathComponent("Contents/MacOS/Glint")
        guard app.resolvingSymlinksInPath().lastPathComponent == "Glint.app",
              FileManager.default.isExecutableFile(atPath: executable.path),
              let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "com.cetinhasan.Glint.macOS",
              info["CFBundleExecutable"] as? String == "Glint",
              info["GlintInstallChannel"] as? String == channel,
              info["CFBundleShortVersionString"] as? String == version.description else { throw UpdateFailure.invalid }
        try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", app.path],
                in: app.deletingLastPathComponent(), failure: .invalid)
    }

    static func swap(_ candidate: URL, _ destination: URL) throws {
        guard candidate.resolvingSymlinksInPath().path == candidate.path,
              destination.resolvingSymlinksInPath().path == destination.path,
              renamex_np(candidate.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
            throw UpdateFailure.replace
        }
    }
}
