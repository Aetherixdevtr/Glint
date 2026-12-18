import Foundation

private final class AssetRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(Installation.isAssetURL(request.url) ? request : nil)
    }
}

extension Installation {
    static func isAssetURL(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.user == nil, url.password == nil,
              url.port == nil, let host = url.host else { return false }
        return ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"].contains(host)
    }

    private static func download(_ url: URL, to file: URL, limit: Int) async throws {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpAdditionalHeaders = ["Accept-Encoding": "identity"]
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 180
        let session = URLSession(configuration: config, delegate: AssetRedirects(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        do {
            let (bytes, response) = try await session.bytes(from: url)
            guard isAssetURL(response.url), (response as? HTTPURLResponse)?.statusCode == 200,
                  response.expectedContentLength <= limit else { throw UpdateFailure.fetch }
            try Data().write(to: file, options: .withoutOverwriting)
            let handle = try FileHandle(forWritingTo: file)
            defer { try? handle.close() }
            var chunk = Data()
            var count = 0
            for try await byte in bytes {
                guard count < limit else { throw UpdateFailure.fetch }
                count += 1
                chunk.append(byte)
                if chunk.count == 65536 {
                    try handle.write(contentsOf: chunk)
                    chunk.removeAll(keepingCapacity: true)
                }
            }
            guard count > 0, response.expectedContentLength < 0 || count == response.expectedContentLength else { throw UpdateFailure.fetch }
            try handle.write(contentsOf: chunk)
            try handle.close()
        } catch { throw UpdateFailure.reporting(error, fallback: .fetch) }
    }

    static func installBinary(_ version: ReleaseVersion, signer: ReleaseSigner, destination: URL) async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: folder) }
        let url = URL(string: "https://github.com/Aetherixdevtr/Glint/releases/download/v\(version)/Glint-\(version).zip")!
        let zip = folder.appendingPathComponent("release.zip")
        try await download(url.appendingPathExtension("sig"), to: zip.appendingPathExtension("sig"), limit: 8192)
        try await download(url, to: zip, limit: 64 * 1024 * 1024)
        guard detect(.main) == .binary(destination) else { throw UpdateFailure.location }
        try applyArchive(zip, version: version, signer: signer, destination: destination)
    }

    static func applyArchive(_ zip: URL, version: ReleaseVersion, signer: ReleaseSigner, destination: URL) throws {
        try signer.verifyArchive(zip, signature: zip.appendingPathExtension("sig"))
        let fm = FileManager.default
        let stage = destination.deletingLastPathComponent().appendingPathComponent(".glint-" + UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: stage) }
        try run("/usr/bin/ditto", ["-x", "-k", zip.path, stage.path], in: stage, failure: .unpack)
        guard try fm.contentsOfDirectory(atPath: stage.path) == ["Glint.app"] else { throw UpdateFailure.invalid }
        let candidate = stage.appendingPathComponent("Glint.app")
        try validate(candidate, version: version, channel: "binary")
        guard ReleaseSigner.installed(in: candidate) == signer else { throw UpdateFailure.trust }
        try replaceIfNewer(candidate, destination: destination, version: version, channel: "binary", signer: signer)
    }

    static func replaceIfNewer(_ candidate: URL, destination: URL, version: ReleaseVersion,
                               channel: String, signer: ReleaseSigner) throws {
        func metadata(_ app: URL) throws -> (ReleaseVersion, Int) {
            let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            guard let info = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
                  let raw = info["CFBundleShortVersionString"] as? String, let v = ReleaseVersion(raw),
                  let build = info["CFBundleVersion"] as? String, let n = Int(build), n > 0 else {
                throw UpdateFailure.invalid
            }
            return (v, n)
        }
        // Read from disk again in case another installer ran during the download.
        let (current, oldBuild) = try metadata(destination)
        try validate(destination, version: current, channel: channel)
        guard ReleaseSigner.installed(in: destination) == signer, current < version,
              try metadata(candidate).1 > oldBuild else { throw UpdateFailure.trust }
        try swap(candidate, destination)
    }
}
