import Foundation

struct ReleaseVersion: Comparable, Sendable, CustomStringConvertible {
    let major: Int, minor: Int, patch: Int

    init?(_ value: String) {
        let fields = value.split(separator: ".", omittingEmptySubsequences: false)
        guard fields.count == 3, let a = Int(fields[0]), let b = Int(fields[1]), let c = Int(fields[2]),
              a >= 0, b >= 0, c >= 0, value == "\(a).\(b).\(c)" else { return nil }
        (major, minor, patch) = (a,b,c)
    }

    var description: String { "\(major).\(minor).\(patch)" }

    static func < (lhs: Self, rhs: Self) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}

private final class FeedPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

struct GitHubRelease: Decodable, Sendable {
    let tag_name: String
    let draft: Bool
    let prerelease: Bool

    var version: ReleaseVersion? {
        guard !draft, !prerelease, tag_name.first == "v" else { return nil }
        return ReleaseVersion(String(tag_name.dropFirst()))
    }

    static let metadataLimit = 1_048_576

    static func readVersion<Body: AsyncSequence>(_ bytes: Body, length: Int64) async throws -> ReleaseVersion
        where Body.Element == UInt8 {
        guard length <= metadataLimit else { throw URLError(.dataLengthExceedsMaximum) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < metadataLimit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        guard let version = try JSONDecoder().decode(Self.self, from: data).version else {
            throw URLError(.badServerResponse)
        }
        return version
    }

    static func latest() async throws -> ReleaseVersion {
        let url = URL(string: "https://api.github.com/repos/Aetherixdevtr/Glint/releases/latest")!
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 25
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: FeedPolicy(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: url)
        request.setValue("Glint-macOS", forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        guard response.url == url, (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try await readVersion(bytes, length: response.expectedContentLength)
    }
}

@MainActor
public final class UpdateController {
    public let version: String
    public private(set) var status = "Henüz denetlenmedi."
    public private(set) var busy = false
    public private(set) var installed = false
    public var changed: (() -> Void)?
    private var offered: ReleaseVersion?
    private let defaults: UserDefaults
    private var schedule: Task<Void, Never>?
    private let installation: Installation?
    private let latest: @MainActor () async throws -> ReleaseVersion
    public var relaunch: ((URL) async throws -> Void)?
    public var usesHomebrew: Bool {
        if case .homebrew = installation { return true }
        return false
    }
    private var upgrade: (@MainActor (ReleaseVersion) async throws -> Void)?
    public var channel: String { installation?.title ?? "Yönetilmeyen kurulum" }
    public var canCheck: Bool { ReleaseVersion(version) != nil }
    public var canInstall: Bool { offered != nil && upgrade != nil && !installed && !busy }
    public var notes: URL? {
        guard let offered else { return nil }
        return URL(string: "https://github.com/Aetherixdevtr/Glint/releases/tag/v\(offered)")
    }

    public convenience init() {
        let bundle = Bundle.main
        let installation = Installation.detect(bundle)
        self.init(version: bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Geliştirme",
                  installation: installation, defaults: .standard,
                  latest: { try await GitHubRelease.latest() }, upgrade: nil)
        if let installation, installation.supportsUpgrade {
            upgrade = { [weak self] version in
                try await installation.upgrade(to: version) { [weak self] text in
                    self?.status = text
                    self?.changed?()
                }
            }
        }
    }

    init(version: String, installation: Installation?, defaults: UserDefaults,
         latest: @escaping @MainActor () async throws -> ReleaseVersion,
         upgrade: (@MainActor (ReleaseVersion) async throws -> Void)?) {
        self.version = version
        self.installation = installation
        self.defaults = defaults
        self.latest = latest
        self.upgrade = upgrade
        scheduleCheck()
    }

    public var automaticChecks: Bool {
        get { defaults.bool(forKey: "checkGlintUpdates") }
        set {
            defaults.set(newValue, forKey: "checkGlintUpdates")
            scheduleCheck()
        }
    }

    private func scheduleCheck() {
        schedule?.cancel()
        guard canCheck, automaticChecks, !installed else { return }
        let last = defaults.object(forKey: "lastGlintUpdateCheck") as? Date ?? .distantPast
        let delay = min(86400, max(0, last.timeIntervalSinceNow + 86400))
        schedule = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.check()
        }
    }

    public func check() {
        guard !busy, !installed, let current = ReleaseVersion(version) else { return }
        defaults.set(Date(), forKey: "lastGlintUpdateCheck")
        scheduleCheck()
        busy = true
        status = "GitHub sürümleri denetleniyor…"
        changed?()
        Task {
            do {
                let newest = try await latest()
                offered = newest > current ? newest : nil
                if offered != nil {
                    status = "Glint \(newest) hazır." + (upgrade == nil ? " Bu kurulumu elle güncelle." : "")
                } else {
                    status = "Daha yeni bir kararlı sürüm yok."
                }
            } catch {
                offered = nil
                status = "GitHub’a erişilemedi veya sürüm doğrulanamadı. Daha sonra tekrar dene."
            }
            busy = false
            changed?()
        }
    }

    public func install() {
        guard canInstall, let upgrade, let offered else { return }
        busy = true
        schedule?.cancel()
        status = usesHomebrew ? "İmzalı kaynak kodu doğrulanıyor…" : "Güncelleniyor. Bu işlem birkaç dakika sürebilir."
        changed?()
        Task {
            do {
                try await upgrade(offered)
                installed = true
                if case .homebrew(let brew) = installation, let relaunch {
                    status = "Yeni sürüm açılıyor…"
                    changed?()
                    do {
                        try await relaunch(brew.active.resolvingSymlinksInPath())
                        status = "Güncelleme tamamlandı."
                    } catch {
                        status = "Kurulum tamamlandı. Glint’i kapatıp Uygulamalar’dan tekrar aç."
                    }
                } else {
                    status = "Güncelleme kuruldu. Glint’ten çıkıp uygulamayı yeniden aç."
                }
            } catch {
                status = UpdateFailure.reporting(error, fallback: .replace).localizedDescription
                scheduleCheck()
            }
            busy = false
            changed?()
        }
    }
}
