// SPDX-License-Identifier: GPL-3.0-only
// GitHub release discovery and verified download for the native Mac launcher.
import AppKit
import CryptoKit
import Darwin
import Foundation

enum MacUpdateChannel: String, CaseIterable, Identifiable {
    case stable, previews
    var id: String { rawValue }
}

struct MacUpdateVersion: Comparable {
    let numbers: [Int]
    let prerelease: [String]

    init?(_ tag: String) {
        guard tag.first == "v", (6...100).contains(tag.utf8.count),
              tag.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) ||
                                  (97...122).contains($0) || $0 == 45 || $0 == 46 }) else { return nil }
        let components = tag.dropFirst().split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let units = components[0].split(separator: ".", omittingEmptySubsequences: false)
        let numberParts = units.compactMap { unit -> Int? in
            guard unit == "0" || unit.first != "0",
                  unit.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(unit)
        }
        guard units.count == 3, numberParts.count == 3, numberParts.allSatisfy({ $0 >= 0 }) else { return nil }
        let pre = components.count == 1 ? [] : components[1].split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard pre.allSatisfy({ part in
            !part.isEmpty && (part == "0" || part.first != "0" || !part.utf8.allSatisfy { (48...57).contains($0) })
        }) else { return nil }
        numbers = numberParts
        prerelease = pre
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.numbers != rhs.numbers { return lhs.numbers.lexicographicallyPrecedes(rhs.numbers) }
        if lhs.prerelease.isEmpty != rhs.prerelease.isEmpty { return !lhs.prerelease.isEmpty }
        for (a, b) in zip(lhs.prerelease, rhs.prerelease) where a != b {
            let ad = a.utf8.allSatisfy { (48...57).contains($0) }
            let bd = b.utf8.allSatisfy { (48...57).contains($0) }
            if ad != bd { return ad }
            if ad && a.utf8.count != b.utf8.count { return a.utf8.count < b.utf8.count }
            return a.utf8.lexicographicallyPrecedes(b.utf8)
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }
}

struct MacUpdateCandidate: Equatable {
    let tag: String
    let preview: Bool
    let url: URL
    let size: Int
    let digest: String
    var signatureAsset: MacUpdateSignatureAsset?
}

struct MacUpdateSignatureAsset: Equatable {
    let url: URL
    let size: Int
    let digest: String
}

enum MacUpdateError: Error, Equatable {
    case invalidMetadata, unableToVerify, notVersioned, network
}

private struct GitHubReleaseAsset: Decodable {
    let name: String
    let browser_download_url: String
    let size: Int
    let digest: String?
    let state: String
}

private struct GitHubRelease: Decodable {
    let tag_name: String
    let draft: Bool
    let prerelease: Bool
    let assets: [GitHubReleaseAsset]
}

private final class MacUpdateRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    let hosts: Set<String>
    init(_ hosts: Set<String>) { self.hosts = hosts }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(Self.allows(request.url, hosts: hosts) ? request : nil)
    }

    static func allows(_ url: URL?, hosts: Set<String>) -> Bool {
        guard let url, url.scheme == "https", let host = url.host, hosts.contains(host),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return false }
        return true
    }
}

enum MacLauncherUpdates {
    static let releasesURL = URL(string: "https://github.com/dantemorrigan/the_dante-s_imperium/releases")!
    private static let feed = URL(string: "https://api.github.com/repos/dantemorrigan/the_dante-s_imperium/releases?per_page=30")!
    private static let downloadHosts: Set<String> = ["github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"]
    private static let maxArchive = 250 * 1024 * 1024
    private static let publisherPin = "9U/GB/wrznqKxJAgcyMb6U7hW+BneKYCcHDgUynctJY="

    private static func digestHex(_ raw: String?) -> String? {
        guard let raw, raw.hasPrefix("sha256:") else { return nil }
        let hash = String(raw.dropFirst(7)).lowercased()
        guard hash.utf8.count == 64, hash.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return hash
    }

    static func verifyPublisher(_ signature: Data, candidate: MacUpdateCandidate) throws {
        try verifyPublisher(signature, candidate: candidate, pin: publisherPin)
    }

    private static func verifyPublisher(_ signature: Data, candidate: MacUpdateCandidate, pin: String) throws {
        guard signature.count <= 100,
              let encoded = String(data: signature, encoding: .ascii)?.trimmingCharacters(in: .newlines),
              let raw = Data(base64Encoded: encoded), raw.count == 64, raw.base64EncodedString() == encoded,
              let pk = Data(base64Encoded: pin),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: pk) else {
            throw MacUpdateInstallError.badSignature
        }
        let signed = "Imperium Desktop Update v1\n\(candidate.tag)\n\(candidate.url.lastPathComponent)\n\(candidate.size)\n\(candidate.digest)\n"
        guard key.isValidSignature(raw, for: Data(signed.utf8)) else { throw MacUpdateInstallError.badSignature }
    }

    static func signedCompanion(_ candidate: MacUpdateCandidate) async throws -> Data {
        guard let companion = candidate.signatureAsset else { throw MacUpdateInstallError.signatureMissing }
        let session = makeSession()
        defer { session.invalidateAndCancel() }
        let (stream, reply) = try await session.bytes(from: companion.url, delegate: MacUpdateRedirects(downloadHosts))
        guard let reply = reply as? HTTPURLResponse, reply.statusCode == 200,
              MacUpdateRedirects.allows(reply.url, hosts: downloadHosts) else { throw MacUpdateError.network }
        var data = Data()
        for try await byte in stream {
            guard data.count < companion.size else { throw MacUpdateInstallError.badSignature }
            data.append(byte)
        }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == companion.size, digest == companion.digest else { throw MacUpdateInstallError.badSignature }
        try verifyPublisher(data, candidate: candidate)
        return data
    }

    static func installedTag(_ bundle: Bundle = .main) -> String? {
        guard let file = bundle.url(forResource: "ImperiumReleaseTag", withExtension: "txt"),
              let data = try? Data(contentsOf: file), data.count <= 128,
              let tag = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
              MacUpdateVersion(tag) != nil else { return nil }
        return tag
    }

    private static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 10 * 60
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }

    private static func select(_ releases: [GitHubRelease], installedTag: String?, channel: MacUpdateChannel) throws -> MacUpdateCandidate? {
        guard let installedTag, let installed = MacUpdateVersion(installedTag) else { throw MacUpdateError.notVersioned }
        // Select the latest published eligible version first. Do not silently fall back
        // to an older release if its newer sibling is still uploading or malformed.
        guard let release = releases.compactMap({ release -> (MacUpdateVersion, GitHubRelease)? in
            guard !release.draft, let version = MacUpdateVersion(release.tag_name),
                  release.prerelease == !version.prerelease.isEmpty,
                  channel == .previews || !release.prerelease, version > installed else { return nil }
            return (version, release)
        }).max(by: { $0.0 < $1.0 })?.1 else { return nil }
        let normal = "Imperium-Zero-Hour-macOS-arm64.zip"
        let firestorm = "Imperium-Zero-Hour-macOS-arm64-Firestorm.zip"
        let names = release.prerelease ? [firestorm, normal] : [normal]
        let candidates = release.assets.filter { names.contains($0.name) && $0.state == "uploaded" }
        guard candidates.count == 1, let asset = candidates.first, (1...maxArchive).contains(asset.size),
              let hash = digestHex(asset.digest) else { throw MacUpdateError.invalidMetadata }
        let releasePath = releasesURL.appendingPathComponent("download").appendingPathComponent(release.tag_name)
        let expected = releasePath.appendingPathComponent(asset.name)
        guard asset.browser_download_url == expected.absoluteString else { throw MacUpdateError.invalidMetadata }

        let signatureName = asset.name + ".ed25519"
        let signatures = release.assets.filter { $0.name == signatureName }
        var signature: MacUpdateSignatureAsset?
        if !signatures.isEmpty {
            let expectedSignature = releasePath.appendingPathComponent(signatureName)
            guard signatures.count == 1, let sidecar = signatures.first, sidecar.state == "uploaded",
                  (88...90).contains(sidecar.size), let digest = digestHex(sidecar.digest),
                  sidecar.browser_download_url == expectedSignature.absoluteString else { throw MacUpdateError.invalidMetadata }
            signature = MacUpdateSignatureAsset(url: expectedSignature, size: sidecar.size, digest: digest)
        }
        return MacUpdateCandidate(tag: release.tag_name, preview: release.prerelease, url: expected, size: asset.size, digest: hash,
                                  signatureAsset: signature)
    }

    static func check(installedTag: String?, channel: MacUpdateChannel) async throws -> MacUpdateCandidate? {
        guard installedTag != nil else { throw MacUpdateError.notVersioned }
        var request = URLRequest(url: feed)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("Imperium-macOS-Launcher", forHTTPHeaderField: "User-Agent")
        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }
        let (data, reply) = try await session.data(for: request, delegate: MacUpdateRedirects(["api.github.com"]))
        guard let reply = reply as? HTTPURLResponse, reply.statusCode == 200,
              MacUpdateRedirects.allows(reply.url, hosts: ["api.github.com"]), data.count <= 5 * 1024 * 1024 else {
            throw MacUpdateError.network
        }
        return try select(JSONDecoder().decode([GitHubRelease].self, from: data), installedTag: installedTag, channel: channel)
    }

    static func verify(_ url: URL, candidate: MacUpdateCandidate) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, values.fileSize == candidate.size else {
            throw MacUpdateError.unableToVerify
        }
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        var hash = SHA256()
        while let block = try stream.read(upToCount: 1024 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            hash.update(data: block)
        }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard actual == candidate.digest else { throw MacUpdateError.unableToVerify }
    }

    private static func markDownloaded(_ url: URL) throws {
        // A verified update is still a downloaded archive: preserve quarantine.
        // The installer independently verifies the publisher signature and lets
        // LaunchServices apply the same system policy to the extracted bundle.
        let result = url.withUnsafeFileSystemRepresentation { path -> Int32 in
            guard let path else { return -1 }
            let timestamp = String(Int(Date().timeIntervalSince1970), radix: 16)
            let marker = Array("0083;\(timestamp);Imperium;".utf8)
            return marker.withUnsafeBytes { bytes in
                setxattr(path, "com.apple.quarantine", bytes.baseAddress, bytes.count, 0, 0)
            }
        }
        guard result == 0 else { throw MacUpdateError.unableToVerify }
    }

    private static func cachedPath(_ root: URL, candidate: MacUpdateCandidate) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let attrs = try root.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard attrs.isDirectory == true, attrs.isSymbolicLink != true else { throw MacUpdateError.unableToVerify }
        return root.appendingPathComponent("Imperium-Zero-Hour-\(candidate.tag)-\(candidate.digest.prefix(12))-macOS-arm64.zip")
    }

    static func existingArchive(_ candidate: MacUpdateCandidate, root: URL) async throws -> URL? {
        // Hash large archives off the UI actor; a startup check never downloads.
        guard FileManager.default.fileExists(atPath: root.path) else { return nil }
        return try cached(candidate, root: root)
    }

    private static func cached(_ candidate: MacUpdateCandidate, root: URL) throws -> URL? {
        let existing = try cachedPath(root, candidate: candidate)
        guard FileManager.default.fileExists(atPath: existing.path) else { return nil }
        try verify(existing, candidate: candidate)
        try markDownloaded(existing)
        return existing
    }

    static func stage(_ candidate: MacUpdateCandidate, root: URL) async throws -> URL {
        let fm = FileManager.default
        let final = try cachedPath(root, candidate: candidate)
        do {
            if let existing = try cached(candidate, root: root) { return existing }
        } catch MacUpdateError.unableToVerify {
            // Recover only the corrupt updater-owned archive for this exact digest.
            try fm.removeItem(at: final)
        }
        let staging = root.appendingPathComponent("." + UUID().uuidString + ".part")
        defer { try? fm.removeItem(at: staging) }
        let session = makeSession()
        defer { session.finishTasksAndInvalidate() }
        let (download, reply) = try await session.download(from: candidate.url, delegate: MacUpdateRedirects(downloadHosts))
        defer { try? fm.removeItem(at: download) }
        guard let reply = reply as? HTTPURLResponse, reply.statusCode == 200,
              MacUpdateRedirects.allows(reply.url, hosts: downloadHosts) else { throw MacUpdateError.network }
        try verify(download, candidate: candidate)
        try Task.checkCancellation()
        try fm.moveItem(at: download, to: staging)
        try markDownloaded(staging)
        try Task.checkCancellation()
        // Rename within the same private directory, after validation.
        try fm.moveItem(at: staging, to: final)
        return final
    }

    static func verifySelfTests() -> Bool {
        let sampleDigest = String(repeating: "a", count: 64)
        func release(_ tag: String, preview: Bool = false, draft: Bool = false, badHost: Bool = false) -> GitHubRelease {
            let name = preview ? "Imperium-Zero-Hour-macOS-arm64-Firestorm.zip" : "Imperium-Zero-Hour-macOS-arm64.zip"
            let path = (badHost ? "https://mirror.invalid" : releasesURL.absoluteString) + "/download/" + tag + "/" + name
            return GitHubRelease(tag_name: tag, draft: draft, prerelease: preview, assets: [
                GitHubReleaseAsset(name: name, browser_download_url: path, size: 10, digest: "sha256:" + sampleDigest, state: "uploaded")
            ])
        }
        do {
            let candidate = MacUpdateCandidate(tag: "v1.1.0", preview: false,
                url: releasesURL.appendingPathComponent("download/v1.1.0/Imperium-Zero-Hour-macOS-arm64.zip"),
                size: 10, digest: sampleDigest)
            let key = Curve25519.Signing.PrivateKey()
            let pin = key.publicKey.rawRepresentation.base64EncodedString()
            let expected = ["Imperium Desktop Update v1", "v1.1.0", candidate.url.lastPathComponent, "10", sampleDigest, ""]
                .joined(separator: "\n")
            let signature = try key.signature(for: Data(expected.utf8)).base64EncodedString()
            let wire = Data((signature + "\n").utf8)
            try verifyPublisher(wire, candidate: candidate, pin: pin)
            let tampered = MacUpdateCandidate(tag: "v1.1.1", preview: false, url: candidate.url, size: 10, digest: sampleDigest)
            do { try verifyPublisher(wire, candidate: tampered, pin: pin); return false }
            catch MacUpdateInstallError.badSignature {}
            do { try verifyPublisher(wire, candidate: candidate); return false }
            catch MacUpdateInstallError.badSignature {}
        } catch { return false }
        let fixture = [release("v1.0.5"), release("v1.1.0-firestorm-pre.2", preview: true), release("v1.1.0-firestorm-pre.10", preview: true),
                       release("v9.0.0", draft: true), release("v1.0.1")]
        do {
            guard try select(fixture, installedTag: "v1.0.1", channel: .stable)?.tag == "v1.0.5",
                  try select(fixture, installedTag: "v1.0.1", channel: .previews)?.tag == "v1.1.0-firestorm-pre.10",
                  try select(fixture, installedTag: "v1.1.0", channel: .previews) == nil,
                  try select(fixture, installedTag: "v1.1.0-firestorm-pre.2", channel: .stable) == nil,
                  MacUpdateVersion("v1.00.1") == nil, MacUpdateVersion("v1.1.0-") == nil,
                  !MacUpdateRedirects.allows(URL(string: "http://github.com/a"), hosts: downloadHosts),
                  !MacUpdateRedirects.allows(URL(string: "https://github.com.evil.invalid/a"), hosts: downloadHosts) else { return false }
        } catch { return false }
        do {
            _ = try select([release("v2.0.0", badHost: true)], installedTag: "v1.0.1", channel: .stable)
            return false
        } catch MacUpdateError.invalidMetadata {} catch { return false }
        do {
            let fixture = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: fixture) }
            let bytes = Data("test".utf8)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let candidate = MacUpdateCandidate(tag: "v1.1.0-firestorm-pre.10", preview: true, url: releasesURL, size: bytes.count, digest: digest)
            let target = try cachedPath(fixture, candidate: candidate)
            try bytes.write(to: target)
            guard try cached(candidate, root: fixture) == target else { return false }
            try Data("fake".utf8).write(to: target, options: .atomic)
            do { _ = try cached(candidate, root: fixture); return false }
            catch MacUpdateError.unableToVerify {}
        } catch { return false }
        return true
    }
}
