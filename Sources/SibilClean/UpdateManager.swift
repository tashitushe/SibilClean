// SPDX-License-Identifier: GPL-3.0-only
// SibilClean update client. No remote scripts, silent installation or bypasses.
import Foundation
import CryptoKit
import Darwin

enum UpdateManager {
    static let feed = URL(string: "https://api.github.com/repos/tashitushe/SibilClean/releases/latest")!
    static let releasePage = URL(string: "https://github.com/tashitushe/SibilClean/releases/latest")!
    private static let maximumAssetSize: Int64 = 150 * 1024 * 1024
    private static let maximumMetadataSize = 512 * 1024
    // Verified from the developer's existing Xcode project build settings.
    private static let teamID = "4HNA47P33M"

    struct Version: Comparable, Sendable, CustomStringConvertible {
        let major: Int
        let minor: Int
        let patch: Int
        init?(_ raw: String) {
            let value = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
            let components = value.split(separator: ".", omittingEmptySubsequences: false)
            guard components.count == 3 else { return nil }
            let numbers = components.compactMap { part -> Int? in
                guard !part.isEmpty, part.count <= 9,
                      part.utf8.allSatisfy({ (48...57).contains($0) }),
                      part.count == 1 || part.first != "0" else { return nil }
                return Int(part)
            }
            guard numbers.count == 3 else { return nil }
            major = numbers[0]; minor = numbers[1]; patch = numbers[2]
        }
        static func < (lhs: Self, rhs: Self) -> Bool {
            (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
        }
        var description: String { "\(major).\(minor).\(patch)" }
    }
    struct Asset: Sendable {
        enum Kind: Sendable { case zip, pkg }
        let kind: Kind
        let name: String
        let url: URL
        let bytes: Int64
        let digest: String
    }
    struct Release: Sendable {
        let version: Version
        let asset: Asset
        let notes: String
        let page: URL
    }
    enum CheckResult: Sendable {
        case current(Version)
        case available(Release)
    }
    struct Downloaded: Sendable {
        let release: Release
        let url: URL
        let canInstall: Bool
    }
    enum UpdateError: LocalizedError {
        case localVersion, invalidRelease, network, invalidAsset, tooLarge, integrity, unsafeFile, untrustedInstaller
        var errorDescription: String? {
            switch self {
            case .localVersion: "The installed app version could not be determined."
            case .invalidRelease: "GitHub did not return a valid stable SibilClean release."
            case .network: "The official GitHub update service could not be reached."
            case .invalidAsset: "This release does not provide a valid verified update asset."
            case .tooLarge: "The update exceeded its permitted size."
            case .integrity: "The downloaded update did not match the published size and SHA-256."
            case .unsafeFile: "A secure quarantined update file could not be created or verified."
            case .untrustedInstaller: "The installer is not signed and notarized by the expected developer. It was not opened."
            }
        }
    }
    private struct APIRelease: Decodable {
        struct Item: Decodable {
            let name: String
            let size: Int64
            let digest: String?
            let browser_download_url: String
            let state: String
        }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let body: String?
        let assets: [Item]
    }
    static var currentVersion: Version? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(Version.init)
    }
    static func parseRelease(_ data: Data, current: Version) throws -> CheckResult {
        guard data.count <= maximumMetadataSize,
              let raw = try? JSONDecoder().decode(APIRelease.self, from: data),
              !raw.draft, !raw.prerelease,
              let version = Version(raw.tag_name),
              raw.tag_name == "v" + version.description || raw.tag_name == version.description else {
            throw UpdateError.invalidRelease
        }
        guard version > current else { return .current(current) }
        let prefix = "SibilClean-\(version)-macOS-universal"
        func pick(_ kind: Asset.Kind, _ name: String) -> Asset? {
            let matches = raw.assets.filter { $0.name == name }
            guard matches.count == 1, let item = matches.first, item.state == "uploaded",
                  item.size > 0, item.size <= maximumAssetSize,
                  let digest = item.digest, digest.hasPrefix("sha256:"),
                  digest.count == 71,
                  digest.dropFirst(7).utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
                  let url = URL(string: item.browser_download_url),
                  let expected = URL(string: "https://github.com/tashitushe/SibilClean/releases/download/\(raw.tag_name)/\(name)"),
                  url == expected, secureHTTPS(url) else { return nil }
            return Asset(kind: kind, name: name, url: url, bytes: item.size, digest: String(digest.dropFirst(7)))
        }
        guard let asset = pick(.pkg, prefix + ".pkg") ?? pick(.zip, prefix + ".zip"),
              let page = URL(string: "https://github.com/tashitushe/SibilClean/releases/tag/\(raw.tag_name)") else {
            throw UpdateError.invalidAsset
        }
        return .available(.init(version: version, asset: asset, notes: String((raw.body ?? "").prefix(2500)), page: page))
    }
    private static func secureHTTPS(_ url: URL) -> Bool {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return false }
        return parts.scheme == "https" && parts.user == nil && parts.password == nil &&
            (parts.port == nil || parts.port == 443) && parts.fragment == nil
    }
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let initial: URL
        let download: Bool
        init(initial: URL, download: Bool) { self.initial = initial; self.download = download }
        func permits(_ url: URL) -> Bool {
            guard UpdateManager.secureHTTPS(url) else { return false }
            if url == initial { return true }
            return download && url.host == "release-assets.githubusercontent.com"
        }
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            if let url = request.url, permits(url) {
                completionHandler(request)
            } else {
                completionHandler(nil)
            }
        }
    }
    private static func makeSession(_ guardDelegate: RedirectGuard) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = ["User-Agent": "SibilClean-Update"]
        return URLSession(configuration: cfg, delegate: guardDelegate, delegateQueue: nil)
    }
    static func check(current installedVersion: Version? = currentVersion) async throws -> CheckResult {
        guard let current = installedVersion else { throw UpdateError.localVersion }
        let guardDelegate = RedirectGuard(initial: feed, download: false)
        let session = makeSession(guardDelegate)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url: feed)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        let (stream, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url, guardDelegate.permits(finalURL),
              response.expectedContentLength <= Int64(maximumMetadataSize) else { throw UpdateError.network }
        var data = Data()
        for try await byte in stream {
            guard data.count < maximumMetadataSize else { throw UpdateError.tooLarge }
            data.append(byte)
        }
        return try parseRelease(data, current: current)
    }
    // Exclusive owner-only download, with explicit quarantine. Never extracts
    // archives or directly launches unsigned or ad-hoc artifacts.
    static func download(_ release: Release, destinationParent: URL? = nil) async throws -> Downloaded {
        let asset = release.asset
        let redirects = RedirectGuard(initial: asset.url, download: true)
        let session = makeSession(redirects)
        defer { session.invalidateAndCancel() }
        let downloads = try destinationParent ?? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                     appropriateFor: nil, create: false)
        let folder = downloads.appendingPathComponent("SibilClean Update " + UUID().uuidString, isDirectory: true)
        guard folder.withUnsafeFileSystemRepresentation({ $0.map { Darwin.mkdir($0, 0o700) } ?? -1 }) == 0 else {
            throw UpdateError.unsafeFile
        }
        let url = folder.appendingPathComponent(asset.name)
        var keep = false
        defer {
            if !keep {
                _ = url.withUnsafeFileSystemRepresentation { $0.map { Darwin.unlink($0) } ?? -1 }
                _ = folder.withUnsafeFileSystemRepresentation { $0.map { Darwin.rmdir($0) } ?? -1 }
            }
        }
        let fd = url.withUnsafeFileSystemRepresentation { p in
            p.map { Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600) } ?? -1
        }
        guard fd >= 0 else { throw UpdateError.unsafeFile }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        let quarantine = "0001;" + String(Int(Date().timeIntervalSince1970), radix: 16) + ";SibilClean;" + UUID().uuidString
        let attributeSet = quarantine.withCString {
            Darwin.fsetxattr(fd, "com.apple.quarantine", $0, strlen($0), 0, 0)
        }
        guard attributeSet == 0 else { throw UpdateError.unsafeFile }
        let (stream, response) = try await session.bytes(from: asset.url)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              let finalURL = http.url, redirects.permits(finalURL),
              response.expectedContentLength <= maximumAssetSize,
              response.expectedContentLength == -1 || response.expectedContentLength == asset.bytes else {
            throw UpdateError.network
        }
        var count: Int64 = 0
        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var hash = SHA256()
        for try await byte in stream {
            try Task.checkCancellation()
            count += 1
            guard count <= asset.bytes, count <= maximumAssetSize else { throw UpdateError.tooLarge }
            buffer.append(byte)
            if buffer.count == 64 * 1024 {
                hash.update(data: buffer)
                try file.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
            }
        }
        hash.update(data: buffer)
        try file.write(contentsOf: buffer)
        try file.synchronize()
        try file.close()
        guard count == asset.bytes, hex(hash.finalize()) == asset.digest else { throw UpdateError.integrity }
        try verifyFile(url, asset: asset)
        if asset.kind == .pkg { try validatePackage(url) }
        keep = true
        return Downloaded(release: release, url: url, canInstall: asset.kind == .pkg)
    }
    private static func hex<D: Digest>(_ digest: D) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
    private static func verifyFile(_ url: URL, asset: Asset) throws {
        let fd = url.withUnsafeFileSystemRepresentation { p in
            p.map { Darwin.open($0, O_RDONLY | O_NOFOLLOW) } ?? -1
        }
        guard fd >= 0 else { throw UpdateError.unsafeFile }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var state = stat()
        guard fstat(fd, &state) == 0, state.st_mode & UInt16(S_IFMT) == UInt16(S_IFREG),
              state.st_uid == geteuid(), state.st_nlink == 1, state.st_size == asset.bytes,
              state.st_mode & 0o022 == 0, asset.bytes <= maximumAssetSize,
              fgetxattr(fd, "com.apple.quarantine", nil, 0, 0, 0) > 0 else {
            throw UpdateError.unsafeFile
        }
        var hash = SHA256()
        var bytes: Int64 = 0
        while let chunk = try file.read(upToCount: 64 * 1024), !chunk.isEmpty {
            bytes += Int64(chunk.count)
            guard bytes <= asset.bytes else { throw UpdateError.integrity }
            hash.update(data: chunk)
        }
        guard bytes == asset.bytes, hex(hash.finalize()) == asset.digest else { throw UpdateError.integrity }
    }
    private static func command(_ executable: String, _ arguments: [String]) throws -> (Int32, String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C", "LANG": "C"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        try proc.run()
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        guard proc.terminationReason == .exit, output.count < 64 * 1024 else { throw UpdateError.untrustedInstaller }
        return (proc.terminationStatus, String(decoding: output, as: UTF8.self))
    }
    private static func validatePackage(_ url: URL) throws {
        guard url.pathExtension == "pkg" else { throw UpdateError.untrustedInstaller }
        let signature = try command("/usr/sbin/pkgutil", ["--check-signature", url.path])
        // Match the leaf certificate (not a later chain member).
        let lines = signature.1.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let leaf = lines.first { $0.hasPrefix("1. Developer ID Installer: ") }
        guard signature.0 == 0, leaf?.hasSuffix("(" + teamID + ")") == true,
              signature.1.contains("signed by a certificate trusted by macOS") else {
            throw UpdateError.untrustedInstaller
        }
        let assessment = try command("/usr/sbin/spctl", ["--assess", "--type", "install", "--verbose=4", url.path])
        guard assessment.0 == 0,
              assessment.1.split(whereSeparator: \.isNewline).contains(where: { $0 == "source=Notarized Developer ID" }) else {
            throw UpdateError.untrustedInstaller
        }
    }
    // Reverify directly before handing the trusted package to native Installer.
    static func prepareInstaller(_ download: Downloaded) throws {
        guard download.canInstall, download.release.asset.kind == .pkg else { throw UpdateError.untrustedInstaller }
        try verifyFile(download.url, asset: download.release.asset)
        try validatePackage(download.url)
        try verifyFile(download.url, asset: download.release.asset)
    }
}
