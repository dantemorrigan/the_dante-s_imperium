// SPDX-License-Identifier: GPL-3.0-only
// Prepare and replace this one launcher bundle; never touch its external data.
import AppKit
import Darwin
import Foundation
import Security

enum MacUpdateInstallError: String, Error {
    case signatureMissing, badSignature, cannotWrite, unsafeArchive, appInvalid
    case gameActive, privateData, helperUnavailable, systemLaunch, rollbackFailed, approvalMissing
}

private struct MacUpdateTransaction: Codable {
    let path: String
    let oldInode: UInt64
    let device: Int64
    let previousVersion: String
    let candidateVersion: String
    let codeHash: Data
    let releaseAssetName: String
    let releaseAssetSize: Int
    let releaseAssetHash: String
    let publisherSignature: Data
    let token: String
    let russian: Bool
}

final class MacUpdateLease {
    // Keep the write end open until this exact launcher exits.
    private let input: FileHandle
    private let process: Process
    init(_ input: FileHandle, _ process: Process) {
        self.input = input
        self.process = process
    }
}

struct MacUpdatePending {
    let folder: URL
    let version: String
}

enum MacUpdateHandoff {
    case restart(MacUpdateLease)
    case needsSystemApproval(MacUpdatePending)
}

enum MacUpdateInstall {
    private static let bundleName = "Imperium Zero Hour.app"
    private static let bundleID = "com.generalsx.generalsxzh"
    private static let prefix = ".imperium-update-"
    private static let launcherName = "ImperiumLauncher"
    static let pendingPreference = "launcherPendingSystemApproval.v1"

    private static func metadata(_ url: URL) throws -> stat {
        var result = stat()
        guard lstat(url.path, &result) == 0 else { throw MacUpdateInstallError.cannotWrite }
        return result
    }

    private static func plainDirectory(_ url: URL) throws -> stat {
        let info = try metadata(url)
        guard (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == geteuid() else {
            throw MacUpdateInstallError.cannotWrite
        }
        return info
    }

    private static func canonical(_ path: String) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        guard realpath(path, &buffer) != nil else { return nil }
        return String(cString: buffer)
    }

    private static func isWithin(_ item: URL, _ folder: URL) -> Bool {
        let path = canonical(item.path) ?? item.resolvingSymlinksInPath().standardizedFileURL.path
        let root = canonical(folder.path) ?? folder.resolvingSymlinksInPath().standardizedFileURL.path
        return path == root || path.hasPrefix(root + "/")
    }

    private static func appLocation() throws -> URL {
        let raw = Bundle.main.bundleURL.standardizedFileURL
        // Refuse a symlink at the app itself, while accepting macOS system
        // aliases for parents, e.g. /var and /tmp are under /private.
        _ = try plainDirectory(raw)
        guard let resolved = canonical(raw.path) else { throw MacUpdateInstallError.cannotWrite }
        let app = URL(fileURLWithPath: resolved, isDirectory: true)
        guard Bundle.main.bundleIdentifier == bundleID, app.pathExtension == "app",
              !app.path.contains("/AppTranslocation/"),
              !app.path.hasPrefix("/System/") else { throw MacUpdateInstallError.cannotWrite }
        return app
    }

    static func canPrepare(protectedPaths: [URL]) throws {
        let app = try appLocation()
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw MacUpdateInstallError.cannotWrite
        }
        guard !protectedPaths.contains(where: { isWithin($0, app) }) else {
            throw MacUpdateInstallError.privateData
        }
    }

    private static func run(_ executable: URL, _ args: [String]) throws -> Int32 {
        let p = Process()
        p.executableURL = executable
        p.arguments = args
        p.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("DYLD_") }
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        return p.terminationStatus
    }

    private static func signedHash(_ app: URL, version: String) throws -> Data {
        guard let bundle = Bundle(url: app), bundle.bundleIdentifier == bundleID,
              bundle.object(forInfoDictionaryKey: "CFBundlePackageType") as? String == "APPL",
              bundle.object(forInfoDictionaryKey: "CFBundleExecutable") as? String == launcherName,
              MacLauncherUpdates.installedTag(bundle) == version,
              try run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--verify", "--deep", "--strict", app.path]) == 0 else {
            throw MacUpdateInstallError.appInvalid
        }
        var code: SecStaticCode?
        var attributes: CFDictionary?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &attributes) == errSecSuccess,
              let hash = (attributes as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              !hash.isEmpty else { throw MacUpdateInstallError.appInvalid }
        return hash
    }

    private static func processPath(_ pid: Int32) -> String? {
        var space = [CChar](repeating: 0, count: 4096)
        let count = space.withUnsafeMutableBytes { proc_pidpath(pid, $0.baseAddress, UInt32($0.count)) }
        guard count > 0 else { return nil }
        let path = String(cString: space)
        return canonical(path) ?? path
    }

    private static func containsRunningProcess(_ app: URL, except: Int32) -> Bool {
        let estimate = proc_listallpids(nil, 0)
        // Do not continue if a kernel enumeration to check for live bundle
        // processes is unavailable.
        guard estimate > 0 && estimate < 65536 else { return true }
        var pids = [Int32](repeating: 0, count: Int(estimate) + 128)
        let count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        guard count > 0 && count < pids.count else { return true }
        guard let appPath = canonical(app.path) else { return true }
        return pids.prefix(Int(count)).contains { pid in
            guard pid > 0, pid != except, let executable = processPath(pid) else { return false }
            return executable.hasPrefix(appPath + "/")
        }
    }

    // Gatekeeper can approve the candidate yet launch it from an OS-owned,
    // read-only App Translocation mount. In that case the released candidate
    // can't write its canonical-path receipt. Verify the fresh process and
    // the installed bundle independently instead of requiring a writable mount.
    static func translocatedLauncherBundle(_ executable: String) -> URL? {
        // proc_pidpath is already canonicalized by processPath(). Do not use
        // URL.standardizedFileURL for this shape test: on a live mount,
        // Foundation can shorten /private/var to /var.
        let parts = executable.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard executable.hasPrefix("/private/var/folders/"),
              parts.count >= 9, let index = parts.lastIndex(of: "AppTranslocation"),
              parts.count == index + 7, UUID(uuidString: parts[index + 1]) != nil,
              Array(parts.suffix(5)) == ["d", bundleName, "Contents", "MacOS", launcherName]
        else { return nil }
        return URL(fileURLWithPath: "/" + parts.dropLast(3).joined(separator: "/"), isDirectory: true)
    }

    private static func translocatedLaunchMatches(_ pid: Int32, expectedHash: Data, version: String) -> Bool {
        guard let executable = processPath(pid), let bundle = translocatedLauncherBundle(executable) else { return false }
        var filesystem = statfs()
        guard statfs(bundle.path, &filesystem) == 0,
              filesystem.f_flags & UInt32(MNT_RDONLY) != 0,
              (try? signedHash(bundle, version: version)) == expectedHash else { return false }
        var dynamicCode: SecCode?
        var matchedCode: SecStaticCode?
        var attributes: CFDictionary?
        let guest = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, guest, [], &dynamicCode) == errSecSuccess, let dynamicCode,
              SecCodeCheckValidity(dynamicCode, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(dynamicCode, [], &matchedCode) == errSecSuccess, let matchedCode,
              SecCodeCopySigningInformation(matchedCode, SecCSFlags(rawValue: kSecCSSigningInformation), &attributes) == errSecSuccess,
              let hash = (attributes as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              hash == expectedHash else { return false }
        return true
    }

    private static func hasNormalWindow(_ pid: Int32) -> Bool {
        let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return rows.contains { row in
            (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid &&
            (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
        }
    }

    private static func processStart(_ pid: Int32) -> String? {
        var record = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &record, size) == size else { return nil }
        return "\(record.pbi_start_tvsec):\(record.pbi_start_tvusec)"
    }

    private static func quarantined(_ url: URL) throws {
        let value = Array("0083;\(String(Int(Date().timeIntervalSince1970), radix: 16));Imperium;".utf8)
        let result = value.withUnsafeBytes { bytes in
            setxattr(url.path, "com.apple.quarantine", bytes.baseAddress, bytes.count, 0, 0)
        }
        guard result == 0 else { throw MacUpdateInstallError.appInvalid }
    }

    private static func stage(_ app: URL, at folder: URL) throws -> URL {
        let source = try plainDirectory(app)
        let place = try plainDirectory(folder)
        guard source.st_dev == place.st_dev,
              let container = canonical(folder.deletingLastPathComponent().path),
              container == canonical(app.deletingLastPathComponent().path),
              folder.lastPathComponent.hasPrefix(prefix),
              UUID(uuidString: String(folder.lastPathComponent.dropFirst(prefix.count))) != nil,
              place.st_mode & 0o077 == 0 else { throw MacUpdateInstallError.cannotWrite }
        return folder.appendingPathComponent(bundleName, isDirectory: true)
    }

    // Called after explicit UI confirmation. The caller has supplied verified
    // release metadata, ZIP and Ed25519 companion, not a local arbitrary archive.
    static func prepare(candidate: MacUpdateCandidate, archive: URL, signature: Data,
                        protectedPaths: [URL], russian: Bool) async throws -> MacUpdateHandoff {
        try canPrepare(protectedPaths: protectedPaths)
        let app = try appLocation()
        guard let previousVersion = MacLauncherUpdates.installedTag(),
              let old = MacUpdateVersion(previousVersion),
              let new = MacUpdateVersion(candidate.tag), new > old else { throw MacUpdateInstallError.appInvalid }
        try MacLauncherUpdates.verifyPublisher(signature, candidate: candidate)
        guard let executable = Bundle.main.executableURL,
              !containsRunningProcess(app, except: getpid()) else { throw MacUpdateInstallError.gameActive }
        let folder = app.deletingLastPathComponent().appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { throw MacUpdateInstallError.cannotWrite }
        var keep = false
        defer { if !keep { try? FileManager.default.removeItem(at: folder) } }
        let unpacked = try stage(app, at: folder)
        let copied = folder.appendingPathComponent("official.zip")
        try FileManager.default.copyItem(at: archive, to: copied)
        try MacLauncherUpdates.verify(copied, candidate: candidate)
        let extractor = executable.deletingLastPathComponent().appendingPathComponent("ImperiumUpdateExtract")
        let exit = try run(extractor, [copied.path, folder.path])
        guard exit == 0 else { throw MacUpdateInstallError.unsafeArchive }
        _ = try plainDirectory(unpacked)
        let codeHash = try signedHash(unpacked, version: candidate.tag)
        try quarantined(unpacked)
        let current = try plainDirectory(app)
        let request = MacUpdateTransaction(path: app.path, oldInode: UInt64(current.st_ino), device: Int64(current.st_dev),
                                           previousVersion: previousVersion, candidateVersion: candidate.tag,
                                           codeHash: codeHash, releaseAssetName: candidate.url.lastPathComponent,
                                           releaseAssetSize: candidate.size, releaseAssetHash: candidate.digest,
                                           publisherSignature: signature, token: UUID().uuidString, russian: russian)
        try JSONEncoder().encode(request).write(to: folder.appendingPathComponent("transaction.json"), options: .atomic)
        try Task.checkCancellation()

        // If this release is not recognized by Gatekeeper, never close or
        // replace the current app before the user can approve this exact
        // candidate through macOS. A process started by LaunchServices can
        // prove approval, but the eventual installed location is still
        // opened normally and rechecked with rollback on failure.
        if (try? run(URL(fileURLWithPath: "/usr/sbin/spctl"),
                     ["--assess", "--type", "execute", unpacked.path])) != 0 {
            let pending = MacUpdatePending(folder: folder, version: candidate.tag)
            keep = true
            return .needsSystemApproval(pending)
        }
        let lease = try handOff(folder, executable: executable)
        keep = true
        return .restart(lease)
    }

    private static func handOff(_ folder: URL, executable: URL) throws -> MacUpdateLease {
        try Task.checkCancellation()
        let child = Process()
        let input = Pipe(), output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        child.executableURL = executable
        child.arguments = ["--finish-launcher-update", folder.path, String(getpid())]
        child.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("DYLD_") }
        do { try child.run() } catch { throw MacUpdateInstallError.helperUnavailable }
        let reader = output.fileHandleForReading
        defer { try? reader.close() }
        var fd = pollfd(fd: reader.fileDescriptor, events: Int16(POLLIN), revents: 0)
        guard poll(&fd, 1, 45000) == 1, try reader.read(upToCount: 1) == Data([0x55]) else {
            if child.isRunning { child.terminate() }
            throw MacUpdateInstallError.helperUnavailable
        }
        return MacUpdateLease(input.fileHandleForWriting, child)
    }

    private static func approvalRequest(at folder: URL, app: URL) throws -> (MacUpdateTransaction, URL) {
        let candidate = try stage(app, at: folder)
        let request = try JSONDecoder().decode(MacUpdateTransaction.self, from: Data(contentsOf: folder.appendingPathComponent("transaction.json")))
        let current = try plainDirectory(app)
        _ = try plainDirectory(candidate)
        guard canonical(request.path) == canonical(app.path),
              request.oldInode == UInt64(current.st_ino), request.device == Int64(current.st_dev),
              UUID(uuidString: request.token) != nil,
              let before = MacUpdateVersion(request.previousVersion),
              let after = MacUpdateVersion(request.candidateVersion), after > before,
              MacLauncherUpdates.installedTag(Bundle(url: app) ?? .main) == request.previousVersion,
              try signedHash(candidate, version: request.candidateVersion) == request.codeHash else {
            throw MacUpdateInstallError.appInvalid
        }
        return (request, candidate)
    }

    private static func verifyPendingPackage(_ request: MacUpdateTransaction, folder: URL) throws {
        let allowed = ["Imperium-Zero-Hour-macOS-arm64.zip", "Imperium-Zero-Hour-macOS-arm64-Firestorm.zip"]
        guard allowed.contains(request.releaseAssetName), let executable = Bundle.main.executableURL else {
            throw MacUpdateInstallError.badSignature
        }
        let candidate = MacUpdateCandidate(tag: request.candidateVersion, preview: false,
            url: MacLauncherUpdates.releasesURL.appendingPathComponent("download").appendingPathComponent(request.candidateVersion)
                .appendingPathComponent(request.releaseAssetName), size: request.releaseAssetSize, digest: request.releaseAssetHash)
        try MacLauncherUpdates.verifyPublisher(request.publisherSignature, candidate: candidate)
        let archive = folder.appendingPathComponent("official.zip")
        try MacLauncherUpdates.verify(archive, candidate: candidate)
        // Recreate a clean copy only to bind the persisted app CDHash to the
        // publisher-verified ZIP. Never replace the candidate that macOS has
        // just assessed or erase the system's approval/quarantine attributes.
        let comparison = folder.appendingPathComponent("verify-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: comparison, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: comparison) }
        let extractor = executable.deletingLastPathComponent().appendingPathComponent("ImperiumUpdateExtract")
        guard try run(extractor, [archive.path, comparison.path]) == 0,
              try signedHash(comparison.appendingPathComponent(bundleName), version: request.candidateVersion) == request.codeHash else {
            throw MacUpdateInstallError.appInvalid
        }
    }

    static func restorePending(_ path: String) async -> MacUpdatePending? {
        let folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        guard let app = try? appLocation(), let (request, _) = try? approvalRequest(at: folder, app: app) else { return nil }
        return MacUpdatePending(folder: folder, version: request.candidateVersion)
    }

    static func requestSystemApproval(_ pending: MacUpdatePending) async throws {
        let app = try appLocation()
        let (request, candidate) = try approvalRequest(at: pending.folder, app: app)
        try verifyPendingPackage(request, folder: pending.folder)
        _ = try open(candidate, arguments: ["--imperium-update-approval", pending.folder.path, request.token])
    }

    static func continueAfterApproval(_ pending: MacUpdatePending, protectedPaths: [URL]) async throws -> MacUpdateLease {
        try canPrepare(protectedPaths: protectedPaths)
        let app = try appLocation()
        let (request, candidate) = try approvalRequest(at: pending.folder, app: app)
        let proof = pending.folder.appendingPathComponent("approval.complete")
        guard (try? String(contentsOf: proof, encoding: .utf8)) == request.token else { throw MacUpdateInstallError.approvalMissing }
        try verifyPendingPackage(request, folder: pending.folder)
        guard let executable = Bundle.main.executableURL,
              !containsRunningProcess(app, except: getpid()),
              !containsRunningProcess(candidate, except: getpid()) else { throw MacUpdateInstallError.gameActive }
        return try handOff(pending.folder, executable: executable)
    }

    static func discardPending(_ pending: MacUpdatePending) async throws {
        let app = try appLocation()
        let (_, candidate) = try approvalRequest(at: pending.folder, app: app)
        guard !containsRunningProcess(candidate, except: getpid()) else { throw MacUpdateInstallError.gameActive }
        try FileManager.default.removeItem(at: pending.folder)
    }

    // LaunchServices may replay the args, or System Settings may launch the
    // approved app without them. The pending location saved by the old
    // app and exact publisher-verified bundle CDHash cover both cases.
    static func acknowledgeApprovalIfRunning(_ args: [String]) -> Bool {
        guard args.first != "--imperium-update-resumed" else { return false }
        let explicit = args.count == 3 && args.first == "--imperium-update-approval"
        let running = Bundle.main.bundleURL.standardizedFileURL
        let ownParent = running.deletingLastPathComponent()
        let knownPath = explicit ? args[1] : ownParent.lastPathComponent.hasPrefix(prefix) ? ownParent.path
            : UserDefaults.standard.string(forKey: pendingPreference)
        guard let knownPath else { return false }
        let folder = URL(fileURLWithPath: knownPath, isDirectory: true).standardizedFileURL
        guard (try? plainDirectory(folder)) != nil,
              let bytes = try? Data(contentsOf: folder.appendingPathComponent("transaction.json")),
              let request = try? JSONDecoder().decode(MacUpdateTransaction.self, from: bytes),
              explicit ? args[2] == request.token : true,
              let runningPath = canonical(running.path), runningPath != canonical(request.path),
              let (checked, _) = try? approvalRequest(at: folder,
                  app: URL(fileURLWithPath: request.path, isDirectory: true)),
              checked.token == request.token,
              let hash = try? signedHash(running, version: request.candidateVersion), hash == request.codeHash else { return false }
        do {
            try Data(request.token.utf8).write(to: folder.appendingPathComponent("approval.complete"), options: .atomic)
            return true
        } catch { return false }
    }

    private static func swap(_ a: URL, _ b: URL) throws {
        guard renamex_np(a.path, b.path, UInt32(RENAME_SWAP)) == 0 else { throw MacUpdateInstallError.cannotWrite }
    }

    private static func open(_ at: URL, arguments: [String]) throws -> Process {
        let request = Process()
        request.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        request.arguments = ["-n", "-a", at.path] + (arguments.isEmpty ? [] : ["--args"] + arguments)
        request.standardOutput = FileHandle.nullDevice
        request.standardError = FileHandle.nullDevice
        request.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("DYLD_") }
        // This is a normal LaunchServices request. Do not execute the new
        // Mach-O directly, bypass quarantine or wait indefinitely on a prompt.
        try request.run()
        return request
    }

    @MainActor private static func report(_ error: MacUpdateInstallError, folder: URL, russian: Bool) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = russian ? "Не удалось завершить обновление Imperium" : "Imperium could not finish updating"
        if error == .rollbackFailed {
            alert.informativeText = russian
                ? "Старая сборка сохранена в папке восстановления. Файлы игры не изменены."
                : "The previous build is in the recovery folder. Your game data was not changed."
        } else if error == .systemLaunch {
            alert.informativeText = russian
                ? "macOS не запустила новую сборку. Старая сборка возвращена. Повторить попытку можно в настройках Imperium, в разделе «Обновления»."
                : "macOS did not launch the new build. The previous build is restored. To retry, open Imperium Settings → Updates."
        } else {
            alert.informativeText = russian
                ? "Обновление не применено. Закройте другие окна игры и проверьте, что приложение доступно для записи."
                : "The update was not applied. Close any other game instances and check that the application folder is writable."
        }
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: russian ? "Папка восстановления" : "Recovery folder")
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
    }

    @MainActor static func finish(_ folderArgument: String, parentPID: Int32) async -> Int32 {
        var ready = false
        var attemptedSwap = false
        var transaction: MacUpdateTransaction?
        let folder = URL(fileURLWithPath: folderArgument, isDirectory: true).standardizedFileURL
        do {
            let app = try appLocation()
            let extracted = try stage(app, at: folder)
            guard parentPID == getppid(), let parentStart = processStart(parentPID),
                  let bin = Bundle.main.executableURL, let expectedExecutable = canonical(bin.path),
                  processPath(parentPID) == expectedExecutable else {
                throw MacUpdateInstallError.helperUnavailable
            }
            let request = try JSONDecoder().decode(MacUpdateTransaction.self, from: Data(contentsOf: folder.appendingPathComponent("transaction.json")))
            transaction = request
            let current = try plainDirectory(app)
            let next = try plainDirectory(extracted)
            guard canonical(request.path) == canonical(app.path), request.device == Int64(current.st_dev),
                  request.oldInode == UInt64(current.st_ino), next.st_dev == current.st_dev,
                  request.previousVersion == MacLauncherUpdates.installedTag(),
                  let before = MacUpdateVersion(request.previousVersion),
                  let after = MacUpdateVersion(request.candidateVersion), after > before,
                  try signedHash(extracted, version: request.candidateVersion) == request.codeHash else {
                throw MacUpdateInstallError.appInvalid
            }
            try verifyPendingPackage(request, folder: folder)
            try FileHandle.standardOutput.write(contentsOf: Data([0x55]))
            ready = true
            // Do not swap if a caller closes stdin but stays alive.
            guard (try FileHandle.standardInput.read(upToCount: 1) ?? Data()).isEmpty else {
                throw MacUpdateInstallError.helperUnavailable
            }
            for _ in 0..<120 {
                if processStart(parentPID) != parentStart { break }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            let final = try plainDirectory(app)
            guard processStart(parentPID) != parentStart,
                  final.st_ino == current.st_ino, final.st_dev == current.st_dev,
                  !containsRunningProcess(app, except: getpid()) else { throw MacUpdateInstallError.gameActive }
            // One same-volume swap: the previous complete .app is now the
            // recovery copy. Sudden termination never leaves an absent bundle.
            let previousProcesses = Set(NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .map(\.processIdentifier))
            try swap(app, extracted)
            attemptedSwap = true

            let witness = folder.appendingPathComponent("launch.complete")
            let systemApproval = (try? String(contentsOf: folder.appendingPathComponent("approval.complete"),
                                               encoding: .utf8)) == request.token
            var acceptedTranslocatedPID: Int32?
            var observedTranslocatedPID: Int32?
            if let launchRequest = try? open(app, arguments: ["--imperium-update-resumed", folder.path, request.token]) {
                for attempt in 0..<100 {
                    if (try? String(contentsOf: witness, encoding: .utf8)) == request.token {
                        // Only delete the previous bundle after the new
                        // launcher proves it has opened its first window.
                        try? FileManager.default.removeItem(at: folder)
                        return 0
                    }
                    if systemApproval && attempt % 8 == 0 {
                        let fresh = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                            .filter { !$0.isTerminated && !previousProcesses.contains($0.processIdentifier) }
                        let confirmed = fresh.first { newApp in
                            let pid = newApp.processIdentifier
                            return translocatedLaunchMatches(pid, expectedHash: request.codeHash,
                                                             version: request.candidateVersion)
                        }
                        if let confirmed {
                            let pid = confirmed.processIdentifier
                            observedTranslocatedPID = pid
                            if confirmed.isFinishedLaunching && hasNormalWindow(pid) {
                                if acceptedTranslocatedPID == pid,
                                   let installed = try? plainDirectory(app),
                                   installed.st_dev == next.st_dev, installed.st_ino == next.st_ino,
                                   (try? signedHash(app, version: request.candidateVersion)) == request.codeHash {
                                    try? FileManager.default.removeItem(at: folder)
                                    return 0
                                }
                                acceptedTranslocatedPID = pid
                            } else {
                                acceptedTranslocatedPID = nil
                            }
                        } else {
                            acceptedTranslocatedPID = nil
                        }
                    }
                    if !systemApproval && !launchRequest.isRunning && launchRequest.terminationStatus != 0 { break }
                    try await Task.sleep(nanoseconds: 150_000_000)
                }
                // Stop a stalled request, never terminate an application
                // process or swap files underneath an already-open instance.
                if launchRequest.isRunning { launchRequest.terminate() }
            }
            if let pid = observedTranslocatedPID,
               NSRunningApplication(processIdentifier: pid)?.isTerminated == false,
               translocatedLaunchMatches(pid, expectedHash: request.codeHash, version: request.candidateVersion) {
                // Don't rollback underneath a running, publisher-verified copy.
                throw MacUpdateInstallError.rollbackFailed
            }
            guard !containsRunningProcess(app, except: getpid()) else { throw MacUpdateInstallError.rollbackFailed }
            do { try swap(app, extracted) } catch { throw MacUpdateInstallError.rollbackFailed }
            attemptedSwap = false
            _ = try? open(app, arguments: [])
            throw MacUpdateInstallError.systemLaunch
        } catch {
            if ready {
                let reason = attemptedSwap ? .rollbackFailed : ((error as? MacUpdateInstallError) ?? .cannotWrite)
                report(reason, folder: folder, russian: transaction?.russian ?? Locale.preferredLanguages.first?.hasPrefix("ru") == true)
            }
            return 1
        }
    }

    // The restarted candidate marks success only after constructing its first
    // window. The ticket is constrained to one private sibling transaction.
    static func markStarted(folderArgument: String, token: String) {
        let folder = URL(fileURLWithPath: folderArgument, isDirectory: true).standardizedFileURL
        guard UUID(uuidString: token) != nil, let app = try? appLocation(),
              (try? stage(app, at: folder)) != nil,
              let bytes = try? Data(contentsOf: folder.appendingPathComponent("transaction.json")),
              let request = try? JSONDecoder().decode(MacUpdateTransaction.self, from: bytes),
              request.token == token, canonical(request.path) == canonical(app.path),
              request.candidateVersion == MacLauncherUpdates.installedTag() else { return }
        try? Data(token.utf8).write(to: folder.appendingPathComponent("launch.complete"), options: .atomic)
    }
}
