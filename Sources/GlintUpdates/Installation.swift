import Darwin
import Foundation

enum UpdateFailure: LocalizedError {
    case location, fetch, trust, build, invalid, replace, diskFull, unpack, manualInstall, formula, brewBuild

    static func reporting(_ error: Error, fallback: UpdateFailure) -> UpdateFailure {
        if let failure = error as? UpdateFailure { return failure }
        let cause = error as NSError
        if (cause.domain == NSPOSIXErrorDomain && cause.code == Int(ENOSPC)) ||
           (cause.domain == NSCocoaErrorDomain && cause.code == CocoaError.fileWriteOutOfSpace.rawValue) {
            return .diskFull
        }
        if let nested = cause.userInfo[NSUnderlyingErrorKey] as? NSError,
           nested.domain == NSPOSIXErrorDomain && nested.code == Int(ENOSPC) { return .diskFull }
        return fallback
    }

    var errorDescription: String? {
        switch self {
        case .formula: "Homebrew paketi henüz hazır değil veya kaynak değişmiş. Daha sonra yeniden dene."
        case .brewBuild: "Homebrew kurulumu tamamlanamadı. Command Line Tools güncellemelerini ve boş alanı kontrol et."
        case .location: "Kurulum konumu değişti. Glint’i yeniden aç."
        case .diskFull: "Güncelleme için yeterli disk alanı yok. Yer açıp tekrar dene."
        case .unpack: "Güncelleme paketi açılamadı. Boş disk alanını ve klasör izinlerini kontrol et."
        case .fetch: "Sürüm indirilemedi. Ağ bağlantını kontrol et."
        case .trust: "Sürüm doğrulanamadı. Kurulum durduruldu."
        case .build: "Derleme başarısız. Xcode kurulumunu ve boş alanı kontrol et."
        case .invalid: "Uygulamanın kimliği, sürümü veya yerel imzası geçersiz."
        case .manualInstall: "Bu disk güvenli otomatik değiştirmeyi desteklemiyor. Mevcut sürüm korundu. Glint’i elle güncelle."
        case .replace: "Uygulama değiştirilemedi. Klasör izinlerini kontrol et."
        }
    }
}

enum Installation: Sendable, Equatable {
    case source(URL)
    case binary(URL)
    case homebrew(HomebrewInstall)

    var supportsUpgrade: Bool {
        ReleaseSigner.installed(in: Bundle.main.bundleURL) != nil
    }

    var title: String {
        switch self {
        case .source: "Kaynak kod"
        case .binary: "Homebrew Cask / ZIP"
        case .homebrew: "Homebrew Formula"
        }
    }

    static func detect(_ bundle: Bundle) -> Self? {
        guard bundle.bundleIdentifier == "com.cetinhasan.Glint.macOS",
              let channel = bundle.infoDictionary?["GlintInstallChannel"] as? String else { return nil }
        return detect(channel: channel, app: bundle.bundleURL, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    static func detect(channel: String, app: URL, home: URL,
                       systemApplications: URL = URL(fileURLWithPath: "/Applications")) -> Self? {
        let actual = app.resolvingSymlinksInPath()
        if channel == "source", let brew = HomebrewInstall.detect(actual) { return .homebrew(brew) }
        guard actual.path == app.path else { return nil }
        if channel == "source", actual.path == home.appendingPathComponent("Applications/Glint.app").path {
            return .source(app)
        }
        if channel == "binary",
           actual.path == systemApplications.appendingPathComponent("Glint.app").path || actual.path == home.appendingPathComponent("Applications/Glint.app").path {
            return .binary(app)
        }
        return nil
    }

    // No shell interpolation. Keep inherited service tokens and Git overrides out of child processes.
    static func output(_ tool: String, _ args: [String], in folder: URL, failure: UpdateFailure) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: url, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try run(tool, args, in: folder, failure: failure, stdout: handle)
        guard try handle.offset() <= 65_536 else { throw failure }
        return try Data(contentsOf: url)
    }

    static func run(_ tool: String, _ args: [String], in folder: URL, failure: UpdateFailure,
                    stdin: FileHandle = .nullDevice, stdout: FileHandle = .nullDevice, homebrew: Bool = false) throws {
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
        ]
        if homebrew {
            process.environment?["HOMEBREW_NO_AUTO_UPDATE"] = "1"
            process.environment?["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
            process.environment?["HOMEBREW_NO_ANALYTICS"] = "1"
            process.environment?["HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK"] = "1"
        }
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw failure }
        process.waitUntilExit()
        guard process.terminationReason == .exit, process.terminationStatus == 0 else { throw failure }
    }

    func upgrade(to version: ReleaseVersion, progress: @escaping @MainActor @Sendable (String) -> Void) async throws {
        try await Task.detached(priority: .utility) {
            guard Self.detect(.main) == self else { throw UpdateFailure.location }
            guard let signer = ReleaseSigner.installed(in: Bundle.main.bundleURL),
                  let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                  let current = ReleaseVersion(raw), current < version else { throw UpdateFailure.trust }
            switch self {
            case .homebrew(let brew):
                try await brew.upgrade(version, signer: signer, progress: progress)
            case .source(let app):
                try Self.installSource(version, signer: signer, destination: app)
            case .binary(let app):
                try await Self.installBinary(version, signer: signer, destination: app)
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
        try run("/usr/bin/codesign", ["--verify", "--strict", "--deep", "--all-architectures", app.path],
                in: app.deletingLastPathComponent(), failure: .invalid)
    }

    static func swap(_ candidate: URL, _ destination: URL) throws {
        guard candidate.resolvingSymlinksInPath().path == candidate.path,
              destination.resolvingSymlinksInPath().path == destination.path else { throw UpdateFailure.replace }
        guard renamex_np(candidate.path, destination.path, UInt32(RENAME_SWAP)) == 0 else {
            // Never fall back to two separate renames. An interruption could remove the live app.
            switch errno {
            case ENOTSUP, EOPNOTSUPP: throw UpdateFailure.manualInstall
            case ENOSPC: throw UpdateFailure.diskFull
            default: throw UpdateFailure.replace
            }
        }
    }
}
