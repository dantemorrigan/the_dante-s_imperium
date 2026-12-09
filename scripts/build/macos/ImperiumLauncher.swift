// Native own-data launcher for Imperium Zero Hour. Build with build-zh-launcher.sh.
import AppKit
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

private let fm = FileManager.default
private let defaultRussianPackURL = URL(string: "https://github.com/dantemorrigan/the_dante-s_imperium/releases/download/lang-ru-v1/Imperium-Zero-Hour-Russian.big")!
private let defaultRussianPackSize: Int64 = 430_087_084
private let defaultRussianPackSHA256 = "db758b0be7017ba03c4d96c7fc8028aee163ec5d9525d72e0ca7a27f49b96684"
private let defaultRussianPackFilename = "Imperium Zero Hour Russian.big"

private func defaultLanguagePackLocation() -> URL {
    fm.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Imperium Zero Hour", isDirectory: true)
        .appendingPathComponent(defaultRussianPackFilename)
}

private func allowedGitHubAssetHost(_ url: URL?) -> Bool {
    guard let url, url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
    return host == "github.com" || host.hasSuffix(".github.com")
        || host == "githubusercontent.com" || host.hasSuffix(".githubusercontent.com")
}

private func sha256Hex(of fileURL: URL) throws -> (Int64, String) {
    let handle = try FileHandle(forReadingFrom: fileURL)
    defer { try? handle.close() }
    var hasher = SHA256()
    var total: Int64 = 0
    while true {
        let chunk = try handle.read(upToCount: 1024 * 1024) ?? Data()
        if chunk.isEmpty { break }
        total += Int64(chunk.count)
        hasher.update(data: chunk)
    }
    let hex = hasher.finalize().map { String(format: "%02x", $0) }.joined()
    return (total, hex)
}

private final class PackDownloadDelegate: NSObject, URLSessionTaskDelegate, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Int) -> Void
    private var lastPercent = -1
    init(onProgress: @escaping @Sendable (Int) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(allowedGitHubAssetHost(request.url) ? request : nil)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : defaultRussianPackSize
        let percent = min(100, max(0, Int((Double(totalBytesWritten) / Double(expected)) * 100.0)))
        if percent != lastPercent {
            lastPercent = percent
            onProgress(percent)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {}
}

private func downloadDefaultLanguagePack(to destination: URL,
                                         onProgress: @escaping @Sendable (Int) -> Void) async throws -> URL {
    let delegate = PackDownloadDelegate(onProgress: onProgress)
    let (tempURL, response) = try await URLSession.shared.download(from: defaultRussianPackURL, delegate: delegate)
    defer { try? fm.removeItem(at: tempURL) }
    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
        throw URLError(.badServerResponse)
    }
    let (size, digest) = try sha256Hex(of: tempURL)
    guard size == defaultRussianPackSize, digest == defaultRussianPackSHA256,
          readArchiveHeader(tempURL) else {
        throw URLError(.cannotDecodeContentData)
    }
    let parent = destination.deletingLastPathComponent()
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let staged = parent.appendingPathComponent(".imperium-pack-\(UUID().uuidString).tmp")
    defer { try? fm.removeItem(at: staged) }
    try fm.copyItem(at: tempURL, to: staged)
    if fm.fileExists(atPath: destination.path) {
        _ = try fm.replaceItemAt(destination, withItemAt: staged)
    } else {
        try fm.moveItem(at: staged, to: destination)
    }
    guard let validated = validLanguagePack(destination) else {
        throw URLError(.cannotDecodeContentData)
    }
    return validated
}

private enum Language: String, CaseIterable, Identifiable {
    case english = "en", russian = "ru"
    var id: String { rawValue }
    var name: String { self == .english ? "English" : "Русский" }
    static var system: Self { Locale.preferredLanguages.first?.hasPrefix("ru") == true ? .russian : .english }
    func t(_ en: String, _ ru: String) -> String { self == .russian ? ru : en }
}

private enum Edition: String, CaseIterable, Identifiable {
    case generals, zeroHour
    var id: String { rawValue }
    var number: String { self == .generals ? "01" : "02" }
    var title: String { self == .generals ? "Command & Conquer: Generals" : "Command & Conquer: Zero Hour" }
    var archives: [String] {
        self == .generals ? ["INI.big", "W3D.big", "Textures.big", "Maps.big"]
                          : ["INIZH.big", "W3DZH.big", "TexturesZH.big", "MapsZH.big"]
    }
    var folderNames: [String] {
        self == .generals ? ["Generals", "Command and Conquer Generals", "Command & Conquer Generals"]
                          : ["GeneralsZH", "GeneralsMD", "Command & Conquer Generals Zero Hour", "Command and Conquer Generals Zero Hour", "Command and Conquer Generals - Zero Hour"]
    }
}

private enum DataProblem: Equatable {
    case unavailable(String), noAccess, missing([String]), badArchive(String), badName(String)
    func detail(_ ui: Language) -> String {
        switch self {
        case .unavailable(let path):
            return ui.t("Folder unavailable: ", "Папка недоступна: ") + path
        case .noAccess:
            return ui.t("Cannot read this folder. Check access or reconnect the drive.",
                        "Не удалось прочитать папку. Проверьте права доступа или подключите диск.")
        case .missing(let names):
            return ui.t("Missing: ", "Не хватает файлов: ") + names.joined(separator: ", ") + "."
        case .badArchive(let name):
            return ui.t("Unreadable, duplicate, or invalid archive: ", "Недоступный, дублирующийся или повреждённый архив: ") + name + "."
        case .badName(let name):
            return ui.t("Required exact filename: ", "Требуется точное имя файла: ") + name + "."
        }
    }
}

private enum DataCheck: Equatable {
    case unselected
    case valid(URL)
    case invalid(DataProblem)
    var directory: URL? { if case let .valid(url) = self { return url }; return nil }
    func detail(_ ui: Language) -> String {
        switch self {
        case .unselected: return ui.t("Choose the folder containing the original game archives.",
                                        "Выберите папку с архивами оригинальной игры.")
        case .valid(let url): return url.path
        case .invalid(let reason): return reason.detail(ui)
        }
    }
}

private func readArchiveHeader(_ url: URL) -> Bool {
    guard let attributes = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
          attributes.isRegularFile == true, let size = attributes.fileSize, size > 16,
          let file = try? FileHandle(forReadingFrom: url) else { return false }
    defer { try? file.close() }
    guard let data = try? file.read(upToCount: 16),
          data.count == 16, data.prefix(4) == Data("BIGF".utf8) else { return false }
    let bytes = [UInt8](data)
    let count = bytes[8..<12].reduce(0) { ($0 << 8) | Int($1) }
    let offset = bytes[12..<16].reduce(0) { ($0 << 8) | Int($1) }
    return count > 0 && offset >= 16 && offset < size &&
           count <= (offset - 16) / 9
}

private func inspect(_ input: URL, for edition: Edition) -> DataCheck {
    let candidate = input.resolvingSymlinksInPath()
    var directory: ObjCBool = false
    guard fm.fileExists(atPath: candidate.path, isDirectory: &directory), directory.boolValue else {
        return .invalid(.unavailable(input.path))
    }
    guard let files = try? fm.contentsOfDirectory(at: candidate, includingPropertiesForKeys: nil,
                                                 options: [.skipsHiddenFiles]) else {
        return .invalid(.noAccess)
    }
    let names = Dictionary(grouping: files, by: { $0.lastPathComponent.lowercased() })
    let missing = edition.archives.filter { names[$0.lowercased()] == nil }
    if !missing.isEmpty { return .invalid(.missing(missing)) }
    for name in edition.archives {
        guard let matches = names[name.lowercased()], matches.count == 1,
              readArchiveHeader(matches[0].resolvingSymlinksInPath()) else {
            return .invalid(.badArchive(name))
        }
    }
    let primary = edition.archives[0]
    guard [primary, primary.lowercased(), primary.uppercased()].contains(where: {
        fm.fileExists(atPath: candidate.appendingPathComponent($0).path)
    }) else {
        return .invalid(.badName(primary))
    }
    return .valid(candidate)
}

private func installationFolders(_ root: URL, edition: Edition) -> [URL] {
    let knownRoots = ["", "data", "Contents/Resources", "Contents/Resources/drive_c/Program Files (x86)/EA Games",
                      "Contents/Resources/drive_c/Program Files/EA Games", "Contents/SharedSupport"]
    return knownRoots.flatMap { relative -> [URL] in
        let base = relative.isEmpty ? root : root.appendingPathComponent(relative)
        return [base] + edition.folderNames.map { base.appendingPathComponent($0) }
    }
}

private func verifiedFolder(_ root: URL, edition: Edition) -> DataCheck {
    let direct = inspect(root, for: edition)
    if direct.directory != nil { return direct }
    for candidate in installationFolders(root, edition: edition).dropFirst() {
        if let location = inspect(candidate, for: edition).directory { return .valid(location) }
    }
    return direct
}

private func validLanguagePack(_ file: URL) -> URL? {
    guard file.isFileURL, file.pathExtension.caseInsensitiveCompare("big") == .orderedSame,
          readArchiveHeader(file.resolvingSymlinksInPath()) else { return nil }
    return file.standardizedFileURL
}

private func engineArguments(generals: URL, zeroHour: URL, languagePack: URL?, extras: [String]) -> [String] {
    var result = ["-assetPath", zeroHour.path, "-generalsAssetPath", generals.path]
    if let languagePack { result += ["-imperium-language-pack", languagePack.path] }
    // The launcher owns this argument. Do not let a stale CLI argument enable Russian while English is selected.
    var skipValue = false
    for extra in extras {
        if skipValue { skipValue = false; continue }
        if extra.caseInsensitiveCompare("-imperium-language-pack") == .orderedSame {
            skipValue = true
            continue
        }
        result.append(extra)
    }
    return result
}

private enum Notice {
    case initial, ready, oneFolder, missingInstall, invalidFolder(Edition, DataProblem)
    case invalidPack, packUnavailable, packSelected, packRemoved
    case downloadingPack(Int), packDownloaded, packDownloadFailed
    case gameDownloadFailed, gameDownloadCancelled
    case runtimeUnavailable, ended(Int32), launchError(String)
    func text(_ ui: Language) -> String {
        switch self {
        case .initial:
            return ui.t("Download the game files or select your existing folders.",
                        "Скачайте файлы игры или укажите существующие папки.")
        case .ready: return ui.t("Both game folders passed the archive check.", "Архивы в обеих папках прошли проверку.")
        case .oneFolder: return ui.t("One folder saved. Select the remaining game folder.",
                                     "Одна папка сохранена. Выберите папку второй игры.")
        case .missingInstall: return ui.t("No installation found. Use Choose Folder to select it.",
                                          "Игру не удалось найти. Укажите папки вручную.")
        case .invalidFolder(let edition, let reason): return edition.title + ": " + reason.detail(ui)
        case .invalidPack: return ui.t("Invalid or unreadable BIG archive. Choose a Zero Hour Russian language pack.",
                                        "Архив BIG повреждён или недоступен. Выберите пакет русского языка для Zero Hour.")
        case .packUnavailable: return ui.t("The Russian pack is unavailable. Download it, re-select it, or switch to English.",
                                            "Русский пакет недоступен. Скачайте его, укажите заново или переключите игру на английский.")
        case .packSelected: return ui.t("Language pack saved. Select Russian to use it in the game.",
                                         "Языковой пакет сохранён. Чтобы применить его, выберите русский язык игры.")
        case .packRemoved: return ui.t("Language pack unlinked. The game will start in English.",
                                        "Языковой пакет отвязан. Игра запустится на английском.")
        case .downloadingPack(let pct): return ui.t("Downloading Russian language pack (\(pct)%)…",
                                                    "Загружается пакет русского языка (\(pct)%)…")
        case .packDownloaded: return ui.t("Russian language pack downloaded and ready.",
                                           "Пакет русского языка загружен и готов к работе.")
        case .gameDownloadFailed:
            return ui.t("Could not install game files. Check your connection and free disk space, then retry.",
                        "Не удалось установить файлы игры. Проверьте подключение и свободное место, затем повторите.")
        case .gameDownloadCancelled:
            return ui.t("Download cancelled. Press Download Game to continue.",
                        "Загрузка отменена. Нажмите «Скачать игру», чтобы продолжить.")
        case .packDownloadFailed: return ui.t("Could not download the Russian language pack. Check your connection or choose a local BIG file.",
                                               "Не удалось скачать русский пакет. Проверьте интернет или выберите локальный файл BIG.")
        case .runtimeUnavailable: return ui.t("This application bundle is missing the game launcher.",
                                               "В комплекте приложения отсутствует файл запуска игры.")
        case .ended(let code):
            return code == 0 ? ui.t("Game closed. Your selections are saved.", "Игра закрыта. Настройки сохранены.")
                             : ui.t("The game exited unexpectedly (code \(code)). Check the game folders and language pack.",
                                    "Игра завершилась с ошибкой (код \(code)). Проверьте папки игры и языковой пакет.")
        case .launchError: return ui.t("Could not start the game. Check access to the application and game folders.",
                                       "Не удалось запустить игру. Проверьте доступ к приложению и игровым папкам.")
        }
    }
}

private struct GameDownloadStatus: Decodable {
    let type: String
    let stage: String?
    let done: Int64?
    let total: Int64?
    let generals: String?
    let zeroHour: String?

    var fraction: Double? {
        guard let done, let total, total > 0 else { return nil }
        return min(1, Double(done) / Double(total))
    }

    func text(_ ui: Language) -> String {
        switch stage {
        case "download":
            return ui.t("Downloading game files…", "Скачиваем файлы игры…")
        case "verify":
            return ui.t("Verifying archive…", "Проверяем архив…")
        case "extract":
            return ui.t("Extracting game files…", "Распаковываем файлы игры…")
        default:
            return ui.t("Connecting to Yandex Disk…", "Подключаемся к Яндекс Диску…")
        }
    }
}

private enum Tone {
    static let base = Color(red: 0.045, green: 0.057, blue: 0.072)
    static let panel = Color(red: 0.079, green: 0.098, blue: 0.124)
    static let line = Color(red: 0.18, green: 0.22, blue: 0.27)
    static let fog = Color(red: 0.66, green: 0.72, blue: 0.77)
    static let amber = Color(red: 1.0, green: 0.69, blue: 0.36)
    static let mint = Color(red: 0.54, green: 0.89, blue: 0.73)
    static let red = Color(red: 1.0, green: 0.62, blue: 0.54)
}

@MainActor private final class Launcher: ObservableObject {
    @Published var checks: [Edition: DataCheck] = [:]
    @Published private var notice = Notice.initial
    @Published private(set) var launchFailed = false
    @Published var uiLanguage: Language {
        didSet { prefs.set(uiLanguage.rawValue, forKey: "launcherLanguage") }
    }
    @Published var gameLanguage: Language {
        didSet {
            prefs.set(gameLanguage.rawValue, forKey: "gameLanguage")
            if gameLanguage == .russian && currentPack == nil && !downloadingPack {
                if let local = validLanguagePack(defaultLanguagePackLocation()) {
                    savedPack = local
                    currentPack = local
                    prefs.set(local.path, forKey: "russianLanguagePack")
                    launchFailed = false
                    notice = .packSelected
                } else {
                    downloadPack(enableRussian: true)
                }
            }
        }
    }
    @Published private(set) var savedPack: URL?
    @Published private(set) var currentPack: URL?
    @Published private(set) var downloadingPack = false
    @Published private(set) var downloadingGame = false
    @Published private(set) var gameDownloadStatus: GameDownloadStatus?
    @Published var playing = false
    private var gameDownload: Process?
    private var gameDownloadCancelled = false
    var busy: Bool { playing || downloadingPack || downloadingGame }
    var window: NSWindow?
    private var runningGame: Process?
    private let prefs: UserDefaults
    private let extras: [String]

    init(extras: [String], prefs: UserDefaults = .standard) {
        self.extras = extras
        self.prefs = prefs
        uiLanguage = prefs.string(forKey: "launcherLanguage").flatMap(Language.init(rawValue:)) ?? .system
        gameLanguage = prefs.string(forKey: "gameLanguage").flatMap(Language.init(rawValue:)) ?? .english
        savedPack = prefs.string(forKey: "russianLanguagePack").map { URL(fileURLWithPath: $0) }
        currentPack = savedPack.flatMap(validLanguagePack)
        if currentPack == nil, let local = validLanguagePack(defaultLanguagePackLocation()) {
            savedPack = local
            currentPack = local
            prefs.set(local.path, forKey: "russianLanguagePack")
        }
        if gameLanguage == .russian && currentPack == nil {
            notice = .packUnavailable
            launchFailed = true
        }
        for edition in Edition.allCases {
            if let path = prefs.string(forKey: setting(edition)) {
                checks[edition] = inspect(URL(fileURLWithPath: path), for: edition)
            } else {
                checks[edition] = .unselected
            }
        }
    }
    var message: String { notice.text(uiLanguage) }
    var canPlay: Bool { ready == 2 && !busy && (gameLanguage == .english || currentPack != nil) }
    var ready: Int { Edition.allCases.filter { checks[$0]?.directory != nil }.count }
    private func setting(_ edition: Edition) -> String { "originalGameFolder." + edition.rawValue }

    private func set(_ url: URL?, for edition: Edition) {
        guard let url else { return }
        let result = verifiedFolder(url, edition: edition)
        guard let validated = result.directory else {
            if checks[edition]?.directory == nil {
                checks[edition] = result
            }
            if case let .invalid(problem) = result { notice = .invalidFolder(edition, problem) }
            launchFailed = true
            return
        }
        checks[edition] = result
        prefs.set(validated.path, forKey: setting(edition))
        launchFailed = false
        notice = ready == 2 ? .ready : .oneFolder
    }

    func choose(_ edition: Edition) {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = edition.title
        panel.message = uiLanguage.t("Select the original game folder or its installed application bundle.",
                                     "Выберите папку оригинальной игры или установленный пакет приложения.")
        panel.prompt = uiLanguage.t("Use This Folder", "Выбрать")
        panel.canChooseDirectories = true
        // Some installations wrap both directories in a Finder application package.
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = checks[edition]?.directory?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                self.set(url, for: edition)
                for other in Edition.allCases where other != edition && self.checks[other]?.directory == nil {
                    for nearby in [url, url.deletingLastPathComponent()] {
                        if let found = verifiedFolder(nearby, edition: other).directory {
                            self.set(found, for: other)
                            break
                        }
                    }
                }
            }
        }
    }

    func locate() {
        let home = fm.homeDirectoryForCurrentUser
        let steam = home.appendingPathComponent("Library/Application Support/Steam/steamapps/common")
        let roots = [home.appendingPathComponent("GeneralsX"), steam,
                     URL(fileURLWithPath: "/Applications/CnC-ZH.app"),
                     home.appendingPathComponent("Applications/CnC-ZH.app")]
        let overrideKeys = [Edition.generals: "CNC_GENERALS_PATH", Edition.zeroHour: "CNC_GENERALS_ZH_PATH"]
        var added = 0
        for edition in Edition.allCases where checks[edition]?.directory == nil {
            let override = ProcessInfo.processInfo.environment[overrideKeys[edition]!] ?? ""
            let candidates = override.isEmpty ? roots : [URL(fileURLWithPath: override)] + roots
            for root in candidates {
                if let directory = verifiedFolder(root, edition: edition).directory {
                    set(directory, for: edition)
                    added += 1
                    break
                }
            }
        }
        if added == 0 && ready < 2 {
            launchFailed = false
            notice = .missingInstall
        }
    }

    func choosePack() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = uiLanguage.t("Russian language pack", "Пакет русского языка")
        panel.message = uiLanguage.t("Choose your own Zero Hour BIG archive. Voice is optional and depends on the archive.",
                                     "Укажите свой архив BIG для Zero Hour. Озвучка необязательна и зависит от содержимого архива.")
        panel.prompt = uiLanguage.t("Use Language Pack", "Выбрать пакет")
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        if let archiveType = UTType(filenameExtension: "big") { panel.allowedContentTypes = [archiveType] }
        panel.directoryURL = savedPack?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let pack = validLanguagePack(url) else {
                    self.launchFailed = true
                    self.notice = .invalidPack
                    return
                }
                self.savedPack = pack
                self.currentPack = pack
                self.prefs.set(pack.path, forKey: "russianLanguagePack")
                self.launchFailed = false
                self.notice = .packSelected
            }
        }
    }

    func downloadPack(enableRussian: Bool = true) {
        guard !busy else { return }
        if let local = validLanguagePack(defaultLanguagePackLocation()) {
            savedPack = local
            currentPack = local
            prefs.set(local.path, forKey: "russianLanguagePack")
            if enableRussian { gameLanguage = .russian }
            launchFailed = false
            notice = .packDownloaded
            return
        }
        downloadingPack = true
        launchFailed = false
        notice = .downloadingPack(0)
        let destination = defaultLanguagePackLocation()
        Task {
            do {
                let pack = try await downloadDefaultLanguagePack(to: destination) { percent in
                    Task { @MainActor in
                        if self.downloadingPack { self.notice = .downloadingPack(percent) }
                    }
                }
                await MainActor.run {
                    self.downloadingPack = false
                    self.savedPack = pack
                    self.currentPack = pack
                    self.prefs.set(pack.path, forKey: "russianLanguagePack")
                    if enableRussian { self.gameLanguage = .russian }
                    self.launchFailed = false
                    self.notice = .packDownloaded
                }
            } catch {
                await MainActor.run {
                    self.downloadingPack = false
                    self.launchFailed = true
                    self.notice = .packDownloadFailed
                }
            }
        }
    }

    func downloadGame() {
        guard !busy else { return }
        let process = Process()
        process.executableURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/ImperiumGameDownloader")
        process.arguments = ["--download-game"]
        process.standardError = FileHandle.nullDevice
        let support = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Imperium Zero Hour", isDirectory: true)
        let status = support.appendingPathComponent("game-download-status.json")
        var environment = ProcessInfo.processInfo.environment
        environment["IMPERIUM_GAME_DATA_DIR"] = support.appendingPathComponent("Game").path
        environment["IMPERIUM_STATUS_FILE"] = status.path
        process.environment = environment
        do {
            try fm.createDirectory(at: support, withIntermediateDirectories: true)
            if fm.fileExists(atPath: status.path) { try fm.removeItem(at: status) }
            try process.run()
        } catch {
            notice = .gameDownloadFailed
            launchFailed = true
            return
        }
        launchFailed = false
        downloadingGame = true
        gameDownloadStatus = nil
        gameDownloadCancelled = false
        gameDownload = process
        Task {
            let decoder = JSONDecoder()
            while process.isRunning {
                if let data = try? Data(contentsOf: status),
                   let update = try? decoder.decode(GameDownloadStatus.self, from: data) {
                    gameDownloadStatus = update
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            downloadingGame = false
            gameDownload = nil
            gameDownloadStatus = nil
            if gameDownloadCancelled {
                notice = .gameDownloadCancelled
                return
            }
            guard process.terminationStatus == 0,
                  let data = try? Data(contentsOf: status),
                  let result = try? decoder.decode(GameDownloadStatus.self, from: data),
                  result.type == "done",
                  let generals = result.generals, !generals.isEmpty,
                  let zeroHour = result.zeroHour, !zeroHour.isEmpty,
                  let generalsFolder = verifiedFolder(URL(fileURLWithPath: generals), edition: .generals).directory,
                  let zeroHourFolder = verifiedFolder(URL(fileURLWithPath: zeroHour), edition: .zeroHour).directory else {
                notice = .gameDownloadFailed
                launchFailed = true
                return
            }
            set(generalsFolder, for: .generals)
            set(zeroHourFolder, for: .zeroHour)
        }
    }

    func cancelGameDownload() {
        guard let gameDownload, gameDownload.isRunning else { return }
        gameDownloadCancelled = true
        gameDownload.terminate()
    }

    func removePack() {
        savedPack = nil
        currentPack = nil
        prefs.removeObject(forKey: "russianLanguagePack")
        gameLanguage = .english
        notice = .packRemoved
        launchFailed = false
    }

    func play() {
        for edition in Edition.allCases {
            if let url = checks[edition]?.directory { checks[edition] = inspect(url, for: edition) }
        }
        guard !playing else { return }
        for edition in Edition.allCases where checks[edition]?.directory == nil {
            if case let .invalid(reason) = checks[edition] { notice = .invalidFolder(edition, reason) }
            launchFailed = true
            return
        }
        guard let generals = checks[.generals]?.directory, let zeroHour = checks[.zeroHour]?.directory else { return }
        currentPack = savedPack.flatMap(validLanguagePack)
        guard gameLanguage == .english || currentPack != nil else {
            notice = .packUnavailable
            launchFailed = true
            return
        }
        let script = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/run.sh")
        guard fm.isExecutableFile(atPath: script.path) else {
            launchFailed = true
            notice = .runtimeUnavailable
            return
        }
        let child = Process()
        child.executableURL = script
        child.arguments = engineArguments(generals: generals, zeroHour: zeroHour,
                                              languagePack: gameLanguage == .russian ? currentPack : nil, extras: extras)
        var env = ProcessInfo.processInfo.environment
        env["CNC_GENERALS_PATH"] = generals.path
        env["CNC_GENERALS_ZH_PATH"] = zeroHour.path
        env["CNC_GENERALS_INSTALLPATH"] = generals.path
        child.environment = env
        child.terminationHandler = { process in
            let exitCode = process.terminationStatus
            Task { @MainActor in
                self.playing = false
                self.runningGame = nil
                self.launchFailed = exitCode != 0
                self.notice = .ended(exitCode)
                self.window?.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
        }
        do {
            try child.run()
            runningGame = child
            playing = true
            window?.orderOut(nil)
        } catch {
            launchFailed = true
            fputs("Imperium launcher: \(error.localizedDescription)\n", stderr)
            notice = .launchError(error.localizedDescription)
        }
    }
}

private struct GridBackdrop: View {
    var body: some View {
        Canvas { context, size in
            var grid = Path()
            for x in stride(from: 0.0, through: size.width, by: 28.0) {
                grid.move(to: CGPoint(x: x, y: 0))
                grid.addLine(to: CGPoint(x: x, y: size.height))
            }
            for y in stride(from: 0.0, through: size.height, by: 28.0) {
                grid.move(to: CGPoint(x: 0, y: y))
                grid.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(grid, with: .color(Tone.line.opacity(0.28)), lineWidth: 0.6)
        }.background(LinearGradient(colors: [Tone.panel, Tone.base], startPoint: .topTrailing, endPoint: .bottomLeading))
    }
}

private struct TacticalButton: ButtonStyle {
    let prominent: Bool
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, prominent ? 20 : 13)
            .padding(.vertical, prominent ? 11 : 8)
            .foregroundStyle(prominent && enabled ? Tone.base : (enabled ? Color.white : Tone.fog))
            .background(prominent && enabled ? Tone.amber : Tone.panel,
                        in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(prominent && enabled ? Tone.amber : Tone.line))
            .opacity(configuration.isPressed ? 0.76 : (enabled ? 1 : 0.58))
    }
}

private struct LauncherView: View {
    @ObservedObject var launcher: Launcher
    private var ui: Language { launcher.uiLanguage }
    var body: some View {
        ZStack {
            GridBackdrop()
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 17) {
                    Image(nsImage: NSApp.applicationIconImage).resizable()
                        .interpolation(.high).frame(width: 83, height: 83)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("THE DANTE’S IMPERIUM")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .tracking(3).foregroundStyle(Tone.amber)
                        Text("ZERO HOUR").font(.system(size: 36, weight: .black))
                            .tracking(1).foregroundStyle(.white)
                        Text(ui.t("Original game data setup", "Настройка файлов игры")).font(.system(size: 13)).foregroundStyle(Tone.fog)
                    }
                    Spacer()
                    Text(ui.t("MACOS  /  LAUNCHER", "MACOS  /  ЛАУНЧЕР"))
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .tracking(1.2).foregroundStyle(Tone.fog)
                }
                Rectangle().fill(Tone.line).frame(height: 1).overlay(alignment: .leading) {
                    Rectangle().fill(Tone.amber).frame(width: 45, height: 1)
                }
                VStack(spacing: 9) {
                    ForEach(Edition.allCases) { edition in row(edition) }
                }
                .disabled(launcher.downloadingGame)
                HStack(spacing: 12) {
                    if launcher.downloadingGame {
                        if let fraction = launcher.gameDownloadStatus?.fraction {
                            ProgressView(value: fraction)
                            Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                                .monospacedDigit().foregroundStyle(Tone.fog)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        Button(ui.t("Cancel", "Отмена")) { launcher.cancelGameDownload() }
                            .buttonStyle(TacticalButton(prominent: false))
                    } else {
                        Button { launcher.downloadGame() } label: {
                            Label(ui.t("Download Game (1.7 GB)", "Скачать игру (1,7 ГБ)"),
                                  systemImage: "arrow.down.circle")
                        }
                        .buttonStyle(TacticalButton(prominent: false))
                        .disabled(launcher.busy)
                    }
                    Spacer()
                }
                languageSection.disabled(launcher.downloadingGame)
                HStack(alignment: .center, spacing: 12) {
                    Button { launcher.locate() } label: { Label(ui.t("Find Installed Copies", "Найти установленную игру"), systemImage: "magnifyingglass") }
                        .buttonStyle(TacticalButton(prominent: false))
                        .disabled(launcher.downloadingGame)
                    Spacer()
                    Button { launcher.play() } label: { Label(ui.t("Launch Zero Hour", "Запустить Zero Hour"), systemImage: "play.fill") }
                        .buttonStyle(TacticalButton(prominent: true))
                        .keyboardShortcut(.defaultAction)
                        .disabled(!launcher.canPlay)
                }
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: launcher.launchFailed ? "exclamationmark.triangle" : "lock.shield")
                    Text(launcher.downloadingGame
                         ? launcher.gameDownloadStatus?.text(ui) ?? ui.t("Connecting to Yandex Disk…", "Подключаемся к Яндекс Диску…")
                         : launcher.message).lineLimit(2)
                    Spacer(minLength: 8)
                    Text("\(launcher.ready)/2 " + ui.t("READY", "ГОТОВО")).font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(launcher.ready == 2 ? Tone.mint : Tone.fog)
                }
                .font(.system(size: 11))
                .foregroundStyle(launcher.launchFailed ? Tone.red : Tone.fog)
                .frame(minHeight: 28, alignment: .topLeading)
                .accessibilityElement(children: .combine)
            }.padding(.horizontal, 34).padding(.vertical, 26)
        }.frame(width: 782, height: 625)
            .preferredColorScheme(.dark)
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                Picker(ui.t("Launcher language", "Язык лаунчера"), selection: $launcher.uiLanguage) {
                    ForEach(Language.allCases) { Text($0.name).tag($0) }
                }
                Picker(ui.t("Game language", "Язык игры"), selection: $launcher.gameLanguage) {
                    Text(Language.english.name).tag(Language.english)
                    Text(Language.russian.name).tag(Language.russian)
                }
                .disabled(launcher.downloadingPack)
                .help(ui.t("Selecting Russian uses your local pack or downloads it automatically from GitHub.",
                           "При выборе русского языка используется локальный пакет или выполняется автозагрузка с GitHub."))
            }
            HStack(spacing: 9) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ui.t("Russian game files", "Файлы русского языка"))
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    if launcher.downloadingPack {
                        Text(ui.t("Downloading from GitHub Release…", "Скачивание из GitHub Release…"))
                            .foregroundStyle(Tone.amber).lineLimit(1)
                    } else if let file = launcher.savedPack {
                        Text(launcher.currentPack == nil ? ui.t("Unavailable: ", "Недоступен: ") + file.lastPathComponent
                                                           : file.lastPathComponent)
                            .foregroundStyle(launcher.currentPack == nil ? Tone.red : Tone.fog)
                            .lineLimit(1).truncationMode(.middle).help(file.path)
                    } else {
                        Text(ui.t("Auto-downloads when Russian is selected, or choose a local BIG file.",
                                  "Скачивается автоматически при выборе русского, либо выберите локальный BIG."))
                            .foregroundStyle(Tone.fog).lineLimit(2)
                    }
                }
                Spacer()
                if launcher.currentPack == nil {
                    Button(ui.t("Download Pack", "Скачать пакет")) { launcher.downloadPack(enableRussian: true) }
                        .buttonStyle(TacticalButton(prominent: false))
                        .disabled(launcher.downloadingPack || launcher.playing)
                }
                if launcher.savedPack != nil {
                    Button(ui.t("Unlink", "Отвязать")) { launcher.removePack() }
                        .buttonStyle(TacticalButton(prominent: false))
                        .disabled(launcher.downloadingPack || launcher.playing)
                }
                Button(ui.t("Choose BIG Pack", "Выбрать архив BIG")) { launcher.choosePack() }
                    .buttonStyle(TacticalButton(prominent: false))
                    .disabled(launcher.downloadingPack || launcher.playing)
            }
        }.font(.system(size: 11)).padding(12)
            .background(Tone.panel, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Tone.line))
    }

    private func row(_ edition: Edition) -> some View {
        let check = launcher.checks[edition] ?? .unselected
        let color: Color
        let status: String
        switch check {
        case .valid: color = Tone.mint; status = ui.t("READY", "ГОТОВО")
        case .invalid: color = Tone.red; status = ui.t("CHECK FOLDER", "ПРОВЕРИТЬ")
        case .unselected: color = Tone.amber; status = ui.t("NEEDED", "НУЖНА ПАПКА")
        }
        return HStack(spacing: 14) {
            Text(edition.number).font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(Tone.amber).frame(width: 29, height: 32)
                .background(Tone.base, in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 5) {
                Text(edition.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                Text(check.detail(ui)).font(.system(size: 11))
                    .foregroundStyle(Tone.fog).lineLimit(1).truncationMode(.middle).help(check.detail(ui))
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 5, height: 5)
                Text(status)
            }.font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(color)
                .fixedSize()
            Button { launcher.choose(edition) } label: {
                Text(check.directory != nil ? ui.t("Change Folder", "Сменить папку") : ui.t("Choose Folder", "Выбрать папку"))
            }
            .buttonStyle(TacticalButton(prominent: false))
            .accessibilityLabel(ui.t("Choose folder for ", "Выбрать папку для ") + edition.title)
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background(Tone.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Tone.line))
    }
}

@MainActor private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launcher: Launcher
    init(_ extras: [String]) { launcher = Launcher(extras: extras) }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 782, height: 625),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Imperium Zero Hour"
        window.titlebarAppearsTransparent = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LauncherView(launcher: launcher))
        window.center()
        launcher.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationWillTerminate(_ notification: Notification) { launcher.cancelGameDownload() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !launcher.playing }
}

@main private struct EntryPoint {
    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        // Used by smoke QA to exercise exactly the validation and argv builders the UI uses.
        if args.first == "--verify-folders" {
            guard args.count == 3 || args.count == 4 else {
                fputs("Usage: --verify-folders GENERALS ZERO_HOUR [RUSSIAN_PACK.big]\n", stderr); exit(2)
            }
            let g = verifiedFolder(URL(fileURLWithPath: args[1]), edition: .generals)
            let z = verifiedFolder(URL(fileURLWithPath: args[2]), edition: .zeroHour)
            guard let generals = g.directory, let zeroHour = z.directory else {
                fputs("Generals: \(g.detail(.english))\nZero Hour: \(z.detail(.english))\n", stderr); exit(1)
            }
            var languagePack: URL?
            if args.count == 4 {
                languagePack = validLanguagePack(URL(fileURLWithPath: args[3]))
                guard languagePack != nil else {
                    fputs(Notice.invalidPack.text(.english) + "\n", stderr); exit(1)
                }
            }
            print("Validated both game folders.")
            for arg in engineArguments(generals: generals, zeroHour: zeroHour, languagePack: languagePack, extras: []) { print(arg) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate(args)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
