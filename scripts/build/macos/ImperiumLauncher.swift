// Native own-data launcher for Imperium Zero Hour. Build with build-zh-launcher.sh.
import AppKit
import CoreText
import SwiftUI
import UniformTypeIdentifiers

private let fm = FileManager.default
private let defaultRussianPackFilename = "Imperium Zero Hour Russian.big"

private var launcherSupport: URL {
    fm.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Imperium Zero Hour", isDirectory: true)
}

private var gameDownloadLocation: URL { launcherSupport.appendingPathComponent("Game", isDirectory: true) }
private var gameDownloadReceipt: URL { launcherSupport.appendingPathComponent("game-download-status.json") }
private var ofsDownloadLocation: URL { launcherSupport.appendingPathComponent("Mods/OperationFirestorm", isDirectory: true) }
private var ofsDownloadReceipt: URL { launcherSupport.appendingPathComponent("ofs-download-status.json") }
private let ofsRequiredArchives = [
    "!OFS_ALPHA_ini.big", "!OFS_ALPHA_art.big", "!OFS_ALPHA_media.big",
    "!OFS_ALPHA_lang_EN.big", "!OFS_ALPHA_Maps.big", "!!OFS_ALPHA_Window_16_9.big",
    "ControlBarHDBaseZH.big", "ControlBarHDEnglishZH.big"
]

private func defaultLanguagePackLocation() -> URL {
    launcherSupport.appendingPathComponent(defaultRussianPackFilename)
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

private func inspectOFSFolder(_ input: URL) -> URL? {
    let candidate = input.resolvingSymlinksInPath()
    var directory: ObjCBool = false
    guard fm.fileExists(atPath: candidate.path, isDirectory: &directory), directory.boolValue,
          let files = try? fm.contentsOfDirectory(at: candidate, includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles]) else { return nil }
    let names = Dictionary(grouping: files, by: { $0.lastPathComponent.lowercased() })
    for required in ofsRequiredArchives {
        guard let matches = names[required.lowercased()], matches.count == 1,
              readArchiveHeader(matches[0].resolvingSymlinksInPath()) else { return nil }
    }
    return candidate
}

private func validOFSFolder(_ root: URL) -> URL? {
    if let direct = inspectOFSFolder(root) { return direct }
    return inspectOFSFolder(root.appendingPathComponent("OperationFirestorm", isDirectory: true))
}

private enum ControlProfile: String, CaseIterable, Identifiable {
    case modern, classic
    var id: String { rawValue }
    func title(_ ui: Language) -> String {
        self == .classic ? ui.t("Classic", "Классическое") : ui.t("Modern", "Современное")
    }
    func help(_ ui: Language) -> String {
        if self == .classic {
            return ui.t("Original Zero Hour shortcuts: arrows move the camera, Esc opens the menu, and Space jumps to the last radar event. Shift does not queue buildings.",
                        "Клавиши Zero Hour: стрелки двигают камеру, Esc открывает меню, пробел переносит к последнему событию радара. Shift не ставит здания в очередь.")
        }
        return ui.t("WASD moves the camera, Space opens the menu, Esc clears selection, and Shift queues buildings.",
                    "WASD двигает камеру, пробел открывает меню, Esc снимает выделение, а Shift ставит здания в очередь.")
    }
}

private func engineArguments(generals: URL, zeroHour: URL, languagePack: URL?, modDir: URL? = nil, controls: ControlProfile = .modern, extras: [String]) -> [String] {
    var result = ["-assetPath", zeroHour.path, "-generalsAssetPath", generals.path]
    if controls == .classic { result += ["-imperium-control-profile", controls.rawValue] }
    if let modDir {
        // Operation Firestorm is English-only; omit the vanilla Russian overlay so mod strings and voices stay intact.
        result += ["-mod", modDir.path]
    } else if let languagePack {
        result += ["-imperium-language-pack", languagePack.path]
    }
    // The launcher owns these arguments. Do not let stale CLI arguments override the UI toggles.
    var skipValue = false
    for extra in extras {
        if skipValue { skipValue = false; continue }
        if extra.caseInsensitiveCompare("-imperium-language-pack") == .orderedSame ||
           extra.caseInsensitiveCompare("-imperium-control-profile") == .orderedSame ||
           extra.caseInsensitiveCompare("-mod") == .orderedSame {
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
    case downloadingPack(Int), packDownloaded, packDownloadFailed, packDownloadCancelled, packDownloadStalled
    case gameDownloadFailed, gameDownloadCancelled, gameFilesRemoved, gameFilesRemovalFailed
    case ofsSelected, ofsInvalid, ofsUnavailable, ofsDownloaded, ofsDownloadFailed, ofsDownloadCancelled, ofsRemoved
    case runtimeUnavailable, ended(Int32), launchError(String)
    case fileCheckPassed, fileCheckIncomplete

    func text(_ ui: Language) -> String {
        switch self {
        case .fileCheckPassed: return ui.t("Both game folders passed verification.", "Обе игровые папки прошли проверку.")
        case .fileCheckIncomplete: return ui.t("Check the two folder entries above.", "Проверьте обе папки выше.")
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
        case .packDownloadCancelled: return ui.t("Language pack download cancelled.", "Загрузка русского пакета отменена.")
        case .packDownloadStalled: return ui.t("No download progress for 45 seconds. Check your connection and retry.",
                                               "45 секунд без загрузки. Проверьте подключение и повторите попытку.")
        case .packDownloaded: return ui.t("Russian language pack downloaded and ready.",
                                           "Пакет русского языка загружен и готов к работе.")
        case .gameDownloadFailed:
            return ui.t("Could not install game files. Check your connection and free disk space, then retry.",
                        "Не удалось установить файлы игры. Проверьте подключение и свободное место, затем повторите.")
        case .gameDownloadCancelled:
            return ui.t("Download cancelled. Press Download Game to continue.",
                        "Загрузка отменена. Нажмите «Скачать игру», чтобы продолжить.")
        case .gameFilesRemoved:
            return ui.t("Downloaded game files moved to Trash. Saves and language pack were not changed.",
                        "Скачанные файлы перемещены в Корзину. Сохранения и языковой пакет не изменены.")
        case .gameFilesRemovalFailed:
            return ui.t("Could not move all downloaded files to Trash. No other folders were removed.",
                        "Не удалось переместить все скачанные файлы в Корзину. Другие папки не удалены.")
        case .ofsSelected:
            return ui.t("Operation Firestorm folder verified and ready.",
                        "Папка Operation Firestorm проверена и готова к запуску.")
        case .ofsInvalid:
            return ui.t("Selected folder is missing required Operation Firestorm Alpha 0.3.18 BIG archives.",
                        "В выбранной папке не хватает обязательных архивов BIG для Operation Firestorm Alpha 0.3.18.")
        case .ofsUnavailable:
            return ui.t("Operation Firestorm is enabled but not installed. Download it, choose its folder, or turn the toggle off.",
                        "Operation Firestorm включён, но не установлен. Скачайте мод, укажите папку или выключите переключатель.")
        case .ofsDownloaded:
            return ui.t("Operation Firestorm Alpha 0.3.18 downloaded and ready.",
                        "Operation Firestorm Alpha 0.3.18 загружен и готов к игре.")
        case .ofsDownloadFailed:
            return ui.t("Could not download Operation Firestorm. Check your connection, free space, or choose a local folder.",
                        "Не удалось скачать Operation Firestorm. Проверьте интернет, свободное место или выберите локальную папку.")
        case .ofsDownloadCancelled:
            return ui.t("Operation Firestorm download cancelled.",
                        "Загрузка Operation Firestorm отменена.")
        case .ofsRemoved:
            return ui.t("Operation Firestorm removed. Base game files and saves were not changed.",
                        "Operation Firestorm удалён. Файлы базовой игры и сохранения не затронуты.")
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
    let mod: String?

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
        case "mirror":
            return ui.t("Trying Google Drive…", "Пробуем Google Диск…")
        default:
            return ui.t("Connecting to download source…", "Подключаемся к источнику загрузки…")
        }
    }

    func modText(_ ui: Language) -> String {
        switch stage {
        case "download":
            return ui.t("Downloading Operation Firestorm…", "Скачиваем Operation Firestorm…")
        case "verify":
            return ui.t("Verifying Operation Firestorm archive…", "Проверяем архив Operation Firestorm…")
        case "extract":
            return ui.t("Extracting Operation Firestorm…", "Распаковываем Operation Firestorm…")
        case "mirror":
            return ui.t("Trying Google Drive…", "Пробуем Google Диск…")
        default:
            return ui.t("Connecting to download source…", "Подключаемся к источнику загрузки…")
        }
    }
}

// A saved picker path is never proof of ownership. Only a completed downloader
// receipt inside the dedicated download location can enable removal.
private struct ManagedGameCopy: Equatable {
    let folders: [URL]
    let receiptDate: Date

    static func locate(root: URL, receipt: URL) -> Self? {
        let root = root.standardizedFileURL
        let receipt = receipt.standardizedFileURL
        guard root.resolvingSymlinksInPath().path == root.path,
              receipt.resolvingSymlinksInPath().path == receipt.path,
              let info = try? receipt.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]),
              info.isRegularFile == true, let size = info.fileSize, (1...65_536).contains(size),
              let receiptDate = info.contentModificationDate, let data = try? Data(contentsOf: receipt),
              let status = try? JSONDecoder().decode(GameDownloadStatus.self, from: data),
              status.type == "done",
              let generals = status.generals, let zeroHour = status.zeroHour else { return nil }

        func owned(_ path: String, edition: Edition) -> URL? {
            guard path.hasPrefix("/") else { return nil }
            let folder = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
            // Path components prevent prefix siblings like Game-backup from qualifying.
            guard folder.pathComponents.count > root.pathComponents.count,
                  folder.pathComponents.starts(with: root.pathComponents),
                  folder.resolvingSymlinksInPath().path == folder.path,
                  inspect(folder, for: edition).directory?.path == folder.path else { return nil }
            return folder
        }

        guard let g = owned(generals, edition: .generals), let z = owned(zeroHour, edition: .zeroHour) else { return nil }
        if g.path == z.path { return Self(folders: [g], receiptDate: receiptDate) }
        guard !g.pathComponents.starts(with: z.pathComponents),
              !z.pathComponents.starts(with: g.pathComponents) else { return nil }
        return Self(folders: [g, z], receiptDate: receiptDate)
    }

    // Do not move a download if links, unusual items, or later user edits
    // are present. These files can still be managed manually in Finder.
    func containsOnlyOriginalFiles(_ folder: URL) -> Bool {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        var failed = false
        guard let directory = try? folder.resourceValues(forKeys: Set(keys)),
              directory.isDirectory == true, directory.isSymbolicLink != true,
              let listing = fm.enumerator(at: folder, includingPropertiesForKeys: keys, options: [], errorHandler: { _, _ in
                  failed = true
                  return false
              }) else { return false }
        for case let file as URL in listing {
            guard let item = try? file.resourceValues(forKeys: Set(keys)), item.isSymbolicLink != true,
                  let changed = item.contentModificationDate, changed <= receiptDate,
                  item.isRegularFile == true || item.isDirectory == true else { return false }
        }
        // A later rename/move into the directory can preserve a file's mtime,
        // but the containing directory's own mtime still changes.
        guard let changed = directory.contentModificationDate, changed <= receiptDate else { return false }
        return !failed
    }
}

private enum DownloadSource: String, CaseIterable, Identifiable {
    case auto, yandex, google
    var id: String { rawValue }

    func title(_ ui: Language) -> String {
        switch self {
        case .auto: return ui.t("Auto (Yandex → Google)", "Авто (Яндекс → Google)")
        case .yandex: return ui.t("Yandex Disk", "Яндекс Диск")
        case .google: return ui.t("Google Drive", "Google Диск")
        }
    }
}

private enum LauncherTheme: String, CaseIterable, Identifiable {
    case dark, light
    var id: String { rawValue }
    var scheme: ColorScheme { self == .light ? .light : .dark }
    var appearance: NSAppearance? { NSAppearance(named: self == .light ? .aqua : .darkAqua) }

    func title(_ ui: Language) -> String {
        self == .light ? ui.t("Light", "Светлая") : ui.t("Dark", "Тёмная")
    }
}

private struct Tone {
    var light: Bool
    private func color(_ dark: UInt32, _ lightColor: UInt32) -> Color {
        let hex = light ? lightColor : dark
        return Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                     blue: Double(hex & 255) / 255)
    }
    var base: Color { color(0x0C0F12, 0xF5F2EB) }
    var panel: Color { color(0x141920, 0xFFFEFA) }
    var line: Color { color(0x2E3845, 0xC6C1B5) }
    var ink: Color { color(0xF6F8FB, 0x202830) }
    var fog: Color { color(0xA8B8C4, 0x4B5964) }
    var amber: Color { color(0xFFB05C, 0x854300) }
    var action: Color { color(0xFFB05C, 0xFFD49D) }
    var actionInk: Color { color(0x0C0F12, 0x422508) }
    var mint: Color { color(0x6BFFA8, 0x236547) }
    var readyPanel: Color { color(0x133626, 0xE2F2E8) }
    var red: Color { color(0xFF9E8A, 0x952F20) }
    var blue: Color { color(0xA6CEFF, 0x225D8C) }
    var bluePanel: Color { color(0x182B3D, 0xE5F0FA) }
    var amberPanel: Color { color(0x382919, 0xFAEBD5) }
}

private enum LauncherPage: Int, Hashable {
    case welcome, files, russian, firestorm, finish, home, settings, faq
    var setup: Bool { rawValue <= Self.finish.rawValue }
}

@MainActor private final class Launcher: ObservableObject {
    @Published var page: LauncherPage
    private let installedUpdateTag = MacLauncherUpdates.installedTag()
    private let updateFolder = launcherSupport.appendingPathComponent("Launcher Updates", isDirectory: true)
    @Published var autoUpdates: Bool {
        didSet {
            prefs.set(autoUpdates, forKey: "launcherAutoUpdates.v1")
            if autoUpdates { checkForUpdates(background: true) }
            else { stopUpdateWork() }
        }
    }
    @Published var updateChannel: MacUpdateChannel {
        didSet {
            prefs.set(updateChannel.rawValue, forKey: "launcherUpdateChannel.v1")
            stopUpdateWork()
            if let pendingSystemApproval {
                updateStatus = .waitingForApproval(pendingSystemApproval)
            } else {
                updateStatus = .idle
                if autoUpdates { checkForUpdates(background: true) }
            }
        }
    }
    @Published private(set) var updateStatus: UpdateStatus = .idle
    private var updateWork: Task<Void, Never>?
    private var updateGeneration = 0
    private var updateLease: MacUpdateLease?
    private var pendingSystemApproval: MacUpdatePending?
    @Published private(set) var approvalStatusNeedsAction = false

    @Published var updateConfirmation: MacUpdateCandidate?
    @Published var confirmUpdateInstall = false

    enum UpdateStatus {
        case idle, checking, current, available(MacUpdateCandidate), installing(MacUpdateCandidate)
        case staged(MacUpdateCandidate, URL), failed(MacUpdateError), installFailed(MacUpdateInstallError)
        case waitingForApproval(MacUpdatePending)
        var busy: Bool {
            switch self { case .checking, .installing: true; default: false }
        }
        var isInstalling: Bool {
            if case .installing = self { return true }
            return false
        }
        var isWaiting: Bool {
            if case .waitingForApproval = self { return true }
            return false
        }
    }

    var installedRelease: String? { installedUpdateTag }

    func stopUpdateWork() {
        updateGeneration += 1
        updateWork?.cancel()
        updateWork = nil
        if updateStatus.busy { updateStatus = .idle }
    }

    func checkForUpdates(background: Bool = false) {
        guard !updateStatus.busy, pendingSystemApproval == nil, !background || autoUpdates else { return }
        guard let installedUpdateTag else {
            if !background { updateStatus = .failed(.notVersioned) }
            return
        }
        let generation = updateGeneration
        let channel = updateChannel
        updateStatus = .checking
        updateWork = Task {
            do {
                let found = try await MacLauncherUpdates.check(installedTag: installedUpdateTag, channel: channel)
                guard !Task.isCancelled, generation == updateGeneration else { return }
                if let found {
                    if let file = try? await MacLauncherUpdates.existingArchive(found, root: updateFolder) {
                        guard !Task.isCancelled, generation == updateGeneration else { return }
                        updateStatus = .staged(found, file)
                    } else {
                        guard !Task.isCancelled, generation == updateGeneration else { return }
                        updateStatus = .available(found)
                    }
                } else {
                    updateStatus = .current
                }
            } catch {
                guard !Task.isCancelled, generation == updateGeneration else { return }
                updateStatus = .failed((error as? MacUpdateError) ?? .network)
            }
        }
    }

    private var pathsNotToMove: [URL] {
        Edition.allCases.compactMap {
            prefs.string(forKey: "originalGameFolder." + $0.rawValue).map { URL(fileURLWithPath: $0) }
        } + [savedPack, savedOFS].compactMap { $0 }
    }

    func startupUpdate() {
        guard let path = prefs.string(forKey: MacUpdateInstall.pendingPreference) else {
            checkForUpdates(background: true)
            return
        }
        updateStatus = .checking
        Task {
            if let pending = await MacUpdateInstall.restorePending(path) {
                pendingSystemApproval = pending
                updateStatus = .waitingForApproval(pending)
            } else {
                prefs.removeObject(forKey: MacUpdateInstall.pendingPreference)
                updateStatus = .idle
                checkForUpdates(background: true)
            }
        }
    }

    func installUpdate(_ candidate: MacUpdateCandidate) {
        guard !updateStatus.busy, !busy, pendingSystemApproval == nil else { return }
        let generation = updateGeneration
        let protected = pathsNotToMove
        let russian = uiLanguage == .russian
        updateStatus = .installing(candidate)
        updateWork = Task {
            do {
                try MacUpdateInstall.canPrepare(protectedPaths: protected)
                let signature = try await MacLauncherUpdates.signedCompanion(candidate)
                let file = try await MacLauncherUpdates.stage(candidate, root: updateFolder)
                guard !Task.isCancelled, generation == updateGeneration else { return }
                let handoff = try await MacUpdateInstall.prepare(candidate: candidate, archive: file, signature: signature,
                                                                 protectedPaths: protected, russian: russian)
                guard !Task.isCancelled, generation == updateGeneration else { return }
                switch handoff {
                case .restart(let lease):
                    updateLease = lease
                    NSApp.terminate(nil)
                case .needsSystemApproval(let pending):
                    pendingSystemApproval = pending
                    prefs.set(pending.folder.path, forKey: MacUpdateInstall.pendingPreference)
                    approvalStatusNeedsAction = false
                    updateStatus = .waitingForApproval(pending)
                    // Explicit update confirmation already occurred. Open only
                    // the validated staged candidate through LaunchServices.
                    requestUpdateApproval()
                }
            } catch {
                guard !Task.isCancelled, generation == updateGeneration else { return }
                if let failure = error as? MacUpdateInstallError {
                    updateStatus = .installFailed(failure)
                } else {
                    updateStatus = .failed((error as? MacUpdateError) ?? .network)
                }
            }
        }
    }

    func requestUpdateApproval() {
        guard let pending = pendingSystemApproval, !approvalStatusNeedsAction else { return }
        approvalStatusNeedsAction = true
        approvalStillMissing = false
        Task {
            do { try await MacUpdateInstall.requestSystemApproval(pending) }
            catch {
                if pendingSystemApproval?.folder == pending.folder {
                    updateStatus = .waitingForApproval(pending)
                    approvalStillMissing = true
                }
            }
            if pendingSystemApproval?.folder == pending.folder { approvalStatusNeedsAction = false }
        }
    }

    func finishApprovedUpdate() {
        guard let pending = pendingSystemApproval, !approvalStatusNeedsAction, !busy else { return }
        approvalStatusNeedsAction = true
        let protected = pathsNotToMove
        Task {
            do {
                let lease = try await MacUpdateInstall.continueAfterApproval(pending, protectedPaths: protected)
                guard pendingSystemApproval?.folder == pending.folder else { return }
                // Restore this same pending update if the helper has to put
                // the old app back. The new app clears the obsolete ticket.
                pendingSystemApproval = nil
                updateLease = lease
                NSApp.terminate(nil)
            } catch {
                if pendingSystemApproval?.folder == pending.folder {
                    approvalStatusNeedsAction = false
                    updateStatus = .waitingForApproval(pending)
                    approvalStillMissing = true
                }
            }
        }
    }

    func cancelSystemApproval() {
        guard let pending = pendingSystemApproval, !approvalStatusNeedsAction else { return }
        approvalStatusNeedsAction = true
        Task {
            do {
                try await MacUpdateInstall.discardPending(pending)
                guard pendingSystemApproval?.folder == pending.folder else { return }
                prefs.removeObject(forKey: MacUpdateInstall.pendingPreference)
                pendingSystemApproval = nil
                approvalStillMissing = false
                updateStatus = .idle
            } catch {
                approvalStillMissing = true
            }
            approvalStatusNeedsAction = false
        }
    }

    @Published private(set) var approvalStillMissing = false

    @Published var showModRemoval = false
    @Published var showGameFiles = false
    @Published var pendingGameRemoval: ManagedGameCopy?
    @Published var confirmGameRemoval = false
    private var clickSound: NSSound?
    private var clickFolders: [String] = []
    private var clickLoading = false

    func playMenuClick() {
        let folders = [checks[.generals]?.directory?.path ?? "-", checks[.zeroHour]?.directory?.path ?? "-"]
        guard folders != ["-", "-"] else { return }
        if folders == clickFolders {
            if let clickSound, !clickSound.isPlaying { clickSound.play() }
            return
        }
        guard !clickLoading, let helper = Bundle.main.executableURL?.deletingLastPathComponent()
            .appendingPathComponent("ImperiumGameDownloader") else { return }
        clickFolders = folders
        clickSound = nil
        clickLoading = true
        Task {
            let sound = await Task.detached(priority: .utility) { () -> Data? in
                let child = Process()
                let output = Pipe()
                child.executableURL = helper
                child.arguments = ["--launcher-menu-click"] + folders
                child.standardOutput = output
                child.standardError = FileHandle.nullDevice
                do { try child.run() } catch { return nil }
                let wave = output.fileHandleForReading.readDataToEndOfFile()
                child.waitUntilExit()
                guard child.terminationStatus == 0, !wave.isEmpty else { return nil }
                return wave
            }.value
            clickLoading = false
            guard let sound, clickFolders == folders else { return }
            clickSound = NSSound(data: sound)
            clickSound?.volume = 0.65
            clickSound?.play()
        }
    }

    @Published var checks: [Edition: DataCheck] = [:]
    @Published private var notice = Notice.initial
    @Published private(set) var launchFailed = false
    @Published var controls: ControlProfile {
        didSet { prefs.set(controls.rawValue, forKey: "launcherControls.v1") }
    }
    @Published var downloadSource: DownloadSource {
        didSet { prefs.set(downloadSource.rawValue, forKey: "launcherDownloadSource.v1") }
    }
    @Published var theme: LauncherTheme {
        didSet {
            prefs.set(theme.rawValue, forKey: "launcherTheme.v1")
            window?.appearance = theme.appearance
        }
    }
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
    @Published var enableOFS: Bool {
        didSet {
            prefs.set(enableOFS, forKey: "enableOperationFirestorm")
            if enableOFS && currentOFS == nil && !downloadingOFS {
                if let local = validOFSFolder(ofsDownloadLocation) {
                    savedOFS = local
                    currentOFS = local
                    prefs.set(local.path, forKey: "operationFirestormFolder")
                    launchFailed = false
                    notice = .ofsSelected
                } else {
                    downloadOFS()
                }
            }
        }
    }
    @Published private(set) var savedOFS: URL?
    @Published private(set) var currentOFS: URL?
    @Published private(set) var downloadingOFS = false
    @Published private(set) var ofsDownloadStatus: GameDownloadStatus?
    @Published var playing = false
    private var packDownload: Process?
    private var packDownloadCancelled = false
    private var gameDownload: Process?
    private var gameDownloadCancelled = false
    private var ofsDownload: Process?
    private var ofsDownloadCancelled = false
    var busy: Bool {
        playing || downloadingPack || downloadingGame || downloadingOFS || updateStatus.isInstalling || approvalStatusNeedsAction
    }
    var window: NSWindow?
    private var runningGame: Process?
    private let prefs: UserDefaults
    private let extras: [String]

    init(extras: [String], prefs: UserDefaults = .standard) {
        self.extras = extras.filter { $0 != "--launcher-setup-preview" }
        self.prefs = prefs
        autoUpdates = prefs.object(forKey: "launcherAutoUpdates.v1") as? Bool ?? true
        let defaultChannel: MacUpdateChannel = MacLauncherUpdates.installedTag()
            .flatMap(MacUpdateVersion.init)?.prerelease.isEmpty == false ? .previews : .stable
        updateChannel = prefs.string(forKey: "launcherUpdateChannel.v1").flatMap(MacUpdateChannel.init(rawValue:)) ?? defaultChannel

        let established = Edition.allCases.allSatisfy {
            prefs.string(forKey: "originalGameFolder." + $0.rawValue) != nil
        }
        let savedStep = prefs.object(forKey: "launcherSetup.v1.step") as? Int
        let needsSetup = !prefs.bool(forKey: "launcherSetup.v1.complete") && (savedStep != nil || !established)
        let requestedPage = savedStep.flatMap(LauncherPage.init(rawValue:)).flatMap { $0.setup ? $0 : nil }
        page = extras.contains("--launcher-setup-preview") ? .welcome : needsSetup ? requestedPage ?? .welcome : .home
        controls = prefs.string(forKey: "launcherControls.v1").flatMap(ControlProfile.init(rawValue:)) ?? .modern
        downloadSource = prefs.string(forKey: "launcherDownloadSource.v1").flatMap(DownloadSource.init(rawValue:)) ?? .auto
        theme = prefs.string(forKey: "launcherTheme.v1").flatMap(LauncherTheme.init(rawValue:)) ?? .dark
        uiLanguage = prefs.string(forKey: "launcherLanguage").flatMap(Language.init(rawValue:)) ?? .system
        gameLanguage = prefs.string(forKey: "gameLanguage").flatMap(Language.init(rawValue:)) ?? .english
        enableOFS = prefs.bool(forKey: "enableOperationFirestorm")
        savedPack = prefs.string(forKey: "russianLanguagePack").map { URL(fileURLWithPath: $0) }
        currentPack = savedPack.flatMap(validLanguagePack)
        if currentPack == nil, let local = validLanguagePack(defaultLanguagePackLocation()) {
            savedPack = local
            currentPack = local
            prefs.set(local.path, forKey: "russianLanguagePack")
        }
        savedOFS = prefs.string(forKey: "operationFirestormFolder").map { URL(fileURLWithPath: $0) }
        currentOFS = savedOFS.flatMap(validOFSFolder)
        if currentOFS == nil, let local = validOFSFolder(ofsDownloadLocation) {
            savedOFS = local
            currentOFS = local
            prefs.set(local.path, forKey: "operationFirestormFolder")
        }
        if enableOFS && currentOFS == nil {
            notice = .ofsUnavailable
            launchFailed = true
        } else if !enableOFS && gameLanguage == .russian && currentPack == nil {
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
        // The default copy is also discoverable if the launcher preferences were reset.
        if let result = completedDownloadReceipt() {
            if checks[.generals]?.directory == nil, let path = result.generals {
                set(URL(fileURLWithPath: path), for: .generals)
            }
            if checks[.zeroHour]?.directory == nil, let path = result.zeroHour {
                set(URL(fileURLWithPath: path), for: .zeroHour)
            }
        }
        locate(reportMissing: false)
        if page.setup && page.rawValue > LauncherPage.files.rawValue && ready < 2 { page = .files }
        if page.setup { prefs.set(page.rawValue, forKey: "launcherSetup.v1.step") }
    }
    var message: String { notice.text(uiLanguage) }
    var canPlay: Bool {
        ready == 2 && !busy && (enableOFS ? currentOFS != nil : (gameLanguage == .english || currentPack != nil))
    }
    var ready: Int { Edition.allCases.filter { checks[$0]?.directory != nil }.count }
    var managedGameCopy: ManagedGameCopy? {
        ManagedGameCopy.locate(root: gameDownloadLocation, receipt: gameDownloadReceipt)
    }
    var isOFSManagedDownload: Bool {
        guard let ofs = currentOFS?.standardizedFileURL else { return false }
        let root = ofsDownloadLocation.standardizedFileURL
        return ofs.pathComponents.starts(with: root.pathComponents)
    }

    private func completedDownloadReceipt() -> GameDownloadStatus? {
        guard managedGameCopy != nil,
              let data = try? Data(contentsOf: gameDownloadReceipt),
              let status = try? JSONDecoder().decode(GameDownloadStatus.self, from: data) else { return nil }
        return status
    }

    func refreshGameFiles() {
        for edition in Edition.allCases {
            if let path = prefs.string(forKey: setting(edition)) {
                checks[edition] = inspect(URL(fileURLWithPath: path), for: edition)
            }
        }
        if let pack = savedPack { currentPack = validLanguagePack(pack) }
        if let ofs = savedOFS {
            currentOFS = validOFSFolder(ofs)
        } else if let local = validOFSFolder(ofsDownloadLocation) {
            savedOFS = local
            currentOFS = local
            prefs.set(local.path, forKey: "operationFirestormFolder")
        }
    }

    func navigate(_ destination: LauncherPage) {
        page = destination
        if destination.setup {
            prefs.set(false, forKey: "launcherSetup.v1.complete")
            prefs.set(destination.rawValue, forKey: "launcherSetup.v1.step")
        }
    }

    func completeSetup() {
        prefs.set(true, forKey: "launcherSetup.v1.complete")
        prefs.removeObject(forKey: "launcherSetup.v1.step")
    }

    func recheckFromSettings() {
        refreshGameFiles()
        notice = ready == 2 ? .fileCheckPassed : .fileCheckIncomplete
        launchFailed = ready != 2
    }

    func showInFinder(_ url: URL) {
        guard fm.fileExists(atPath: url.path) else { refreshGameFiles(); return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func removeDownloadedGame(expected: ManagedGameCopy) {
        guard !busy, managedGameCopy == expected,
              expected.folders.allSatisfy(expected.containsOnlyOriginalFiles) else {
            launchFailed = true
            notice = .gameFilesRemovalFailed
            refreshGameFiles()
            return
        }

        var removed: [URL] = []
        var allRemoved = true
        for folder in expected.folders {
            do {
                try fm.trashItem(at: folder, resultingItemURL: nil)
                removed.append(folder)
            } catch {
                allRemoved = false
                break
            }
        }
        for edition in Edition.allCases {
            if let folder = checks[edition]?.directory,
               removed.contains(where: { folder.pathComponents.starts(with: $0.pathComponents) }) {
                checks[edition] = .unselected
                prefs.removeObject(forKey: setting(edition))
            }
        }
        // A stale receipt must not recover deleted data on the next launch.
        if allRemoved { try? fm.removeItem(at: gameDownloadReceipt) }
        refreshGameFiles()
        locate(reportMissing: false)
        launchFailed = !allRemoved
        notice = allRemoved ? .gameFilesRemoved : .gameFilesRemovalFailed
    }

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

    func locate(reportMissing: Bool = true) {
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
        if reportMissing && added == 0 && ready < 2 {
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
        let process = Process()
        process.executableURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/ImperiumGameDownloader")
        process.arguments = ["--download-russian"]
        process.standardError = FileHandle.nullDevice
        let status = launcherSupport.appendingPathComponent(".russian-download-\(UUID().uuidString).json")
        var environment = ProcessInfo.processInfo.environment
        environment["IMPERIUM_STATUS_FILE"] = status.path
        process.environment = environment
        do {
            try fm.createDirectory(at: launcherSupport, withIntermediateDirectories: true)
            try process.run()
        } catch {
            launchFailed = true
            notice = .packDownloadFailed
            return
        }
        packDownload = process
        packDownloadCancelled = false
        downloadingPack = true
        launchFailed = false
        notice = .downloadingPack(0)
        Task {
            defer {
                downloadingPack = false
                packDownload = nil
                try? fm.removeItem(at: status)
            }
            let decoder = JSONDecoder()
            let clock = ContinuousClock()
            var lastProgress = clock.now
            var received: Int64 = 0
            var stalled = false
            while process.isRunning {
                if let data = try? Data(contentsOf: status),
                   let update = try? decoder.decode(GameDownloadStatus.self, from: data),
                   let done = update.done, done > received {
                    lastProgress = clock.now
                    received = done
                    if let fraction = update.fraction { notice = .downloadingPack(Int(fraction * 100)) }
                }
                if !stalled, !packDownloadCancelled, clock.now - lastProgress >= .seconds(45) {
                    stalled = true
                    process.terminate()
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            if packDownloadCancelled {
                notice = .packDownloadCancelled
                return
            }
            guard !stalled, process.terminationStatus == 0,
                  let data = try? Data(contentsOf: status),
                  let update = try? decoder.decode(GameDownloadStatus.self, from: data),
                  update.type == "done",
                  let pack = validLanguagePack(defaultLanguagePackLocation()) else {
                launchFailed = true
                notice = stalled ? .packDownloadStalled : .packDownloadFailed
                return
            }
            savedPack = pack
            currentPack = pack
            prefs.set(pack.path, forKey: "russianLanguagePack")
            if enableRussian { gameLanguage = .russian }
            notice = .packDownloaded
        }
    }

    func cancelPackDownload() {
        guard let packDownload, packDownload.isRunning else { return }
        packDownloadCancelled = true
        packDownload.terminate()
    }

    func downloadGame() {
        guard !busy else { return }
        refreshGameFiles()
        locate(reportMissing: false)
        guard ready < 2 else { return }
        let process = Process()
        process.executableURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/ImperiumGameDownloader")
        process.arguments = ["--download-game"]
        process.standardError = FileHandle.nullDevice
        let support = launcherSupport
        let status = gameDownloadReceipt
        var environment = ProcessInfo.processInfo.environment
        environment["IMPERIUM_DOWNLOAD_SOURCE"] = downloadSource.rawValue
        environment["IMPERIUM_GAME_DATA_DIR"] = gameDownloadLocation.path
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

    func chooseOFSFolder() {
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.title = "Operation Firestorm"
        panel.message = uiLanguage.t("Select the folder containing Operation Firestorm Alpha 0.3.18 BIG archives.",
                                     "Выберите папку с архивами BIG для Operation Firestorm Alpha 0.3.18.")
        panel.prompt = uiLanguage.t("Use This Folder", "Выбрать")
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = savedOFS?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                guard let folder = validOFSFolder(url) else {
                    self.launchFailed = true
                    self.notice = .ofsInvalid
                    return
                }
                self.savedOFS = folder
                self.currentOFS = folder
                self.prefs.set(folder.path, forKey: "operationFirestormFolder")
                self.enableOFS = true
                self.launchFailed = false
                self.notice = .ofsSelected
            }
        }
    }

    func downloadOFS() {
        guard !busy else { return }
        if let local = validOFSFolder(ofsDownloadLocation) {
            savedOFS = local
            currentOFS = local
            prefs.set(local.path, forKey: "operationFirestormFolder")
            enableOFS = true
            launchFailed = false
            notice = .ofsDownloaded
            return
        }
        let process = Process()
        process.executableURL = Bundle.main.bundleURL
            .appendingPathComponent("Contents/MacOS/ImperiumGameDownloader")
        process.arguments = ["--download-ofs"]
        process.standardError = FileHandle.nullDevice
        let status = ofsDownloadReceipt
        var environment = ProcessInfo.processInfo.environment
        environment["IMPERIUM_DOWNLOAD_SOURCE"] = downloadSource.rawValue
        environment["IMPERIUM_OFS_DATA_DIR"] = ofsDownloadLocation.path
        environment["IMPERIUM_STATUS_FILE"] = status.path
        process.environment = environment
        do {
            try fm.createDirectory(at: launcherSupport, withIntermediateDirectories: true)
            if fm.fileExists(atPath: status.path) { try fm.removeItem(at: status) }
            try process.run()
        } catch {
            notice = .ofsDownloadFailed
            launchFailed = true
            enableOFS = false
            return
        }
        launchFailed = false
        downloadingOFS = true
        ofsDownloadStatus = nil
        ofsDownloadCancelled = false
        ofsDownload = process
        Task {
            let decoder = JSONDecoder()
            while process.isRunning {
                if let data = try? Data(contentsOf: status),
                   let update = try? decoder.decode(GameDownloadStatus.self, from: data) {
                    ofsDownloadStatus = update
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            downloadingOFS = false
            ofsDownload = nil
            ofsDownloadStatus = nil
            if ofsDownloadCancelled {
                enableOFS = false
                notice = .ofsDownloadCancelled
                return
            }
            guard process.terminationStatus == 0,
                  let data = try? Data(contentsOf: status),
                  let result = try? decoder.decode(GameDownloadStatus.self, from: data),
                  result.type == "done",
                  let modPath = result.mod, !modPath.isEmpty,
                  let verified = validOFSFolder(URL(fileURLWithPath: modPath)) else {
                enableOFS = false
                notice = .ofsDownloadFailed
                launchFailed = true
                return
            }
            savedOFS = verified
            currentOFS = verified
            prefs.set(verified.path, forKey: "operationFirestormFolder")
            enableOFS = true
            launchFailed = false
            notice = .ofsDownloaded
        }
    }

    func cancelOFSDownload() {
        guard let ofsDownload, ofsDownload.isRunning else { return }
        ofsDownloadCancelled = true
        ofsDownload.terminate()
    }

    func removeOFS() {
        guard !busy else { return }
        if isOFSManagedDownload, fm.fileExists(atPath: ofsDownloadLocation.path) {
            try? fm.trashItem(at: ofsDownloadLocation, resultingItemURL: nil)
            try? fm.removeItem(at: ofsDownloadReceipt)
        }
        savedOFS = nil
        currentOFS = nil
        prefs.removeObject(forKey: "operationFirestormFolder")
        enableOFS = false
        notice = .ofsRemoved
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
        if let ofs = savedOFS { currentOFS = validOFSFolder(ofs) }
        if enableOFS {
            guard currentOFS != nil else {
                notice = .ofsUnavailable
                launchFailed = true
                return
            }
        } else {
            guard gameLanguage == .english || currentPack != nil else {
                notice = .packUnavailable
                launchFailed = true
                return
            }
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
                                          languagePack: (!enableOFS && gameLanguage == .russian) ? currentPack : nil,
                                          modDir: enableOFS ? currentOFS : nil, controls: controls, extras: extras)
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
    let tone: Tone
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
            context.stroke(grid, with: .color(tone.line.opacity(0.28)), lineWidth: 0.6)
        }.background(LinearGradient(colors: [tone.panel, tone.base], startPoint: .topTrailing, endPoint: .bottomLeading))
    }
}

// The stock menu uses Arial and Courier families for functional text.
// Prefer the same OFL Liberation fonts as the engine, with a square Cyrillic-capable
// display face for the launcher title. Desktop fallbacks remain readable.
private enum LauncherTypography: CaseIterable {
    case display, body, strong, technical

    private var file: String {
        switch self {
        case .display: return "RussoOne-Regular"
        case .body: return "arial"
        case .strong: return "arialbold"
        case .technical: return "couriernew"
        }
    }

    private var postScriptName: String {
        switch self {
        case .display: return "RussoOne-Regular"
        case .body: return "LiberationSans"
        case .strong: return "LiberationSans-Bold"
        case .technical: return "LiberationMono"
        }
    }

    private static let registered: Set<LauncherTypography> = Set(allCases.filter { style in
        guard let url = Bundle.main.url(forResource: style.file, withExtension: "ttf", subdirectory: "fonts") else {
            return false
        }
        _ = CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        let font = CTFontCreateWithName(style.postScriptName as CFString, 13, nil)
        return CTFontCopyPostScriptName(font) as String == style.postScriptName
    })

    func at(_ size: CGFloat) -> Font {
        if Self.registered.contains(self) {
            return .custom(postScriptName, size: size)
        }
        switch self {
        case .display: return .system(size: size, weight: .black)
        case .body: return .system(size: size)
        case .strong: return .system(size: size, weight: .semibold)
        case .technical: return .system(size: size, weight: .medium, design: .monospaced)
        }
    }

    static func verify() -> Bool {
        let sample = Array("ZERO HOUR ЛАУНЧЕР Настройка файлов игры Ёё Йй".utf16)
        let available = registered
        var verified = true
        for style in allCases {
            let font = CTFontCreateWithName(style.postScriptName as CFString, 13, nil)
            var glyphs = Array(repeating: CGGlyph(0), count: sample.count)
            let supported = available.contains(style) &&
                CTFontCopyPostScriptName(font) as String == style.postScriptName &&
                CTFontGetGlyphsForCharacters(font, sample, &glyphs, sample.count)
            print("\(style.postScriptName): \(supported ? "Latin + Cyrillic OK" : "missing")")
            verified = verified && supported
        }
        return verified
    }
}

private struct LauncherClickKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private extension EnvironmentValues {
    var launcherMenuClick: (() -> Void)? {
        get { self[LauncherClickKey.self] }
        set { self[LauncherClickKey.self] = newValue }
    }
}

private struct LauncherScenery: View {
    private static let image = Bundle.main.url(forResource: "imperium-launcher-backdrop", withExtension: "png")
        .flatMap { NSImage(contentsOf: $0) }
    let tone: Tone
    let size: CGSize

    var body: some View {
        if let image = Self.image {
            Image(nsImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .scaleEffect(1.025)
                .blur(radius: 3)
                .overlay(tone.base.opacity(tone.light ? 0.79 : 0.57))
                .overlay(GeometryReader { geometry in
                    RadialGradient(stops: [
                        .init(color: .clear, location: 0.19),
                        .init(color: tone.base.opacity(0.25), location: 0.62),
                        .init(color: tone.base.opacity(0.94), location: 1.0)
                    ], center: .init(x: 0.55, y: 0.45), startRadius: 0,
                       endRadius: max(geometry.size.width, geometry.size.height) * 0.65)
                })
                .clipped()
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}

private struct TacticalButton: ButtonStyle {
    let prominent: Bool
    let tone: Tone
    @Environment(\.isEnabled) private var enabled
    @Environment(\.launcherMenuClick) private var click
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(LauncherTypography.strong.at(13))
            .padding(.horizontal, prominent ? 20 : 13)
            .padding(.vertical, prominent ? 11 : 8)
            .foregroundStyle(prominent && enabled ? tone.actionInk : (enabled ? tone.ink : tone.fog))
            .background(prominent && enabled ? tone.action : tone.panel,
                        in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(prominent && enabled ? tone.amber.opacity(0.65) : tone.line))
            .opacity(configuration.isPressed ? 0.76 : (enabled ? 1 : 0.58))
            .onChange(of: configuration.isPressed) { _, isPressed in
                if enabled, isPressed { click?() }
            }
    }
}

private struct LauncherView: View {

    @ObservedObject var launcher: Launcher
    private var ui: Language { launcher.uiLanguage }
    private var tone: Tone { Tone(light: launcher.theme == .light) }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var page: LauncherPage { launcher.page }

    private func go(_ destination: LauncherPage) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23)) { launcher.navigate(destination) }
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 880
            ZStack {
                GridBackdrop(tone: tone).ignoresSafeArea()
                LauncherScenery(tone: tone, size: geo.size).ignoresSafeArea()
                RadialGradient(colors: [tone.amber.opacity(0.13), .clear], center: .topTrailing,
                               startRadius: 40, endRadius: 620).ignoresSafeArea()
                VStack(spacing: 0) {
                    toolbar
                    Divider()
                    ScrollView {
                        Group {
                            switch page {
                            case .home: home(wide: wide)
                            case .settings: settings
                            case .faq: faq
                            default: setup
                            }
                        }
                        .id(page)
                        .transition(.opacity)
                        .frame(maxWidth: 1120, alignment: .leading)
                        .padding(.horizontal, wide ? 44 : 24)
                        .padding(.vertical, wide ? 32 : 20)
                        .frame(maxWidth: .infinity)
                    }
                    Divider()
                    footer
                }
            }
        }
        .preferredColorScheme(launcher.theme.scheme)
        .environment(\.launcherMenuClick) { launcher.playMenuClick() }
        .sheet(isPresented: $launcher.showGameFiles) { filesSheet }
        .confirmationDialog(ui.t("Install the update and restart Imperium?", "Установить обновление и перезапустить Imperium?"),
                            isPresented: $launcher.confirmUpdateInstall, titleVisibility: .visible) {
            if let candidate = launcher.updateConfirmation {
                Button(ui.t("Install and restart", "Установить и перезапустить")) { launcher.installUpdate(candidate) }
            }
            Button(ui.t("Cancel", "Отмена"), role: .cancel) {}
        } message: {
            Text(ui.t("The launcher will verify the publisher and replace only this app. Game files and settings will stay in place.",
                      "Лаунчер проверит подпись издателя и заменит только это приложение. Файлы игры и настройки останутся на месте."))
        }
        .confirmationDialog(ui.t("Remove Operation Firestorm?", "Убрать Operation Firestorm?"),
                            isPresented: $launcher.showModRemoval, titleVisibility: .visible) {
            Button(launcher.isOFSManagedDownload ? ui.t("Move to Trash", "В Корзину") : ui.t("Unlink", "Отвязать"),
                   role: .destructive) { launcher.removeOFS() }
            Button(ui.t("Cancel", "Отмена"), role: .cancel) {}
        } message: {
            Text(ui.t("Only the mod downloaded by Imperium can be moved to Trash. An imported folder will only be unlinked.",
                      "Только скачанный через Imperium мод можно переместить в Корзину. Выбранная вручную папка будет лишь отвязана."))
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                .frame(width: 34, height: 34).accessibilityHidden(true)
            Text("IMPERIUM").font(LauncherTypography.display.at(16)).tracking(1)
            Spacer()
            if page.setup {
                Text("ZERO HOUR").font(LauncherTypography.technical.at(12)).tracking(3).foregroundStyle(tone.fog)
            } else {
                tool(ui.t("Home", "Главная"), "house", .home)
                tool("FAQ", "questionmark.circle", .faq)
                tool(ui.t("Settings", "Настройки"), "gearshape", .settings)
                if page != .settings {
                    switch launcher.updateStatus {
                    case .available, .staged, .waitingForApproval:
                        Button { go(.settings) } label: { Image(systemName: "arrow.down.circle.fill") }
                            .buttonStyle(TacticalButton(prominent: true, tone: tone))
                            .help(ui.t("Update available", "Доступно обновление"))
                            .accessibilityLabel(ui.t("Update available", "Доступно обновление"))
                    default: EmptyView()
                    }
                }
            }
        }.padding(.horizontal, 22).padding(.vertical, 9)
        .background(tone.base.opacity(0.93))
    }

    private func tool(_ title: String, _ symbol: String, _ target: LauncherPage) -> some View {
        Button { go(target) } label: { Label(title, systemImage: symbol) }
            .buttonStyle(TacticalButton(prominent: page == target, tone: tone))
    }

    private func header(_ kicker: String, _ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kicker).font(LauncherTypography.technical.at(12)).tracking(2.5).foregroundStyle(tone.amber)
            Text(title).font(LauncherTypography.display.at(36)).foregroundStyle(tone.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            Text(detail).font(LauncherTypography.body.at(15)).foregroundStyle(tone.fog)
                .fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: 680, alignment: .leading)
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 21) {
            HStack(spacing: 6) {
                ForEach(0..<5) { number in
                    Capsule().fill(number <= page.rawValue ? tone.amber : tone.line)
                        .frame(width: 28, height: 3)
                }
                Text("\(page.rawValue + 1) / 5").font(LauncherTypography.technical.at(11)).foregroundStyle(tone.fog)
            }.accessibilityLabel(ui.t("Setup step", "Шаг настройки") + " \(page.rawValue + 1)/5")
            switch page {
            case .welcome:
                header("COMMAND & CONQUER  /  ZERO HOUR", ui.t("Welcome to Imperium", "Добро пожаловать в Imperium"),
                       ui.t("A community port of Zero Hour for modern systems. Play the original game on macOS, Windows and Android, or bring friends into a cross-platform match.",
                            "Любительский порт Zero Hour для современных устройств. Играйте в оригинальную игру на macOS, Windows и Android или соберите друзей в кроссплатформенном матче."))
                Picker(ui.t("Launcher language", "Язык лаунчера"), selection: $launcher.uiLanguage) {
                    ForEach(Language.allCases) { Text($0.name).tag($0) }
                }.frame(maxWidth: 310)
                hint(ui.t("This changes the launcher only. The game language is a separate choice.",
                          "Это язык только лаунчера. Язык игры настраивается отдельно."))
            case .files:
                header(ui.t("01 / REQUIRED", "01 / ОБЯЗАТЕЛЬНО"), ui.t("Install the game files", "Установите файлы игры"),
                       ui.t("The launcher needs both Generals and Zero Hour. Download them or select your existing folders.",
                            "Понадобятся обе игры: Generals и Zero Hour. Скачайте файлы или выберите существующие папки."))
                downloadSourcePicker
                gameSection
                hint(ui.t("Next unlocks when both folders pass validation.",
                          "Кнопка «Далее» станет доступна, когда обе папки пройдут проверку."))
            case .russian:
                header(ui.t("02 / OPTIONAL", "02 / ПО ЖЕЛАНИЮ"), ui.t("Russian localization", "Русская локализация"),
                       ui.t("Install the Russian text pack for the original game, or continue in English. You can change this later in Settings.",
                            "Установите русский текст для оригинальной игры или продолжите на английском. Это можно изменить в настройках."))
                languageSection
            case .firestorm:
                header(ui.t("03 / OPTIONAL", "03 / ПО ЖЕЛАНИЮ"), "Operation Firestorm",
                       ui.t("An optional fan-made overhaul with new units and mechanics. It runs in English and does not replace the original game.",
                            "Необязательный фанатский мод с новыми юнитами и механиками. Он запускается на английском и не заменяет оригинал."))
                downloadSourcePicker
                modSection
            case .finish:
                header(ui.t("SETUP COMPLETE", "НАСТРОЙКА ЗАВЕРШЕНА"), ui.t("Ready for deployment", "Всё готово к игре"),
                       ui.t("Your files are ready. Change paths, language or the mod any time in Settings.",
                            "Файлы готовы. Папки, язык и мод можно изменить в настройках в любой момент."))
                statusCards
            default: EmptyView()
            }
        }
    }

    private func hint(_ text: String) -> some View {
        Label(text, systemImage: "info.circle").font(LauncherTypography.body.at(13))
            .foregroundStyle(tone.fog).fixedSize(horizontal: false, vertical: true)
            .help(text)
    }

    private func home(wide: Bool) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 44))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 22))
        return layout {
            VStack(alignment: .leading, spacing: 18) {
                Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                    .frame(width: 72, height: 72).accessibilityHidden(true)
                header("THE DANTE’S IMPERIUM", "ZERO HOUR",
                       launcher.enableOFS ? "Operation Firestorm" :
                        ui.t("The original campaign, skirmishes and battles with friends.",
                             "Оригинальные кампании, схватки с ботами и матчи с друзьями."))
                Button { launcher.play() } label: {
                    Label(ui.t("Play", "Играть"), systemImage: "play.fill")
                        .padding(.horizontal, 31).padding(.vertical, 5)
                }
                .buttonStyle(TacticalButton(prominent: true, tone: tone))
                .disabled(!launcher.canPlay)
                .keyboardShortcut(.defaultAction)
                if !launcher.canPlay && !launcher.busy {
                    Button(ui.t("Open Settings", "Открыть настройки")) { go(.settings) }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            statusCards.frame(maxWidth: wide ? 330 : 600, alignment: .leading)
        }.padding(.vertical, wide ? 48 : 12)
    }

    private var statusCards: some View {
        VStack(alignment: .leading, spacing: 9) {
            card(ui.t("Game files", "Файлы игры"), launcher.ready == 2 ? ui.t("Verified", "Проверены") : ui.t("Not ready", "Не готовы"),
                 "folder", active: launcher.ready == 2)
            card(ui.t("Game language", "Язык игры"),
                 launcher.enableOFS ? ui.t("English · Firestorm", "Английский · Firestorm") :
                    launcher.gameLanguage == .russian ? (launcher.currentPack != nil ? ui.t("Russian", "Русский") : ui.t("Pack missing", "Нет пакета")) :
                    ui.t("English", "Английский"),
                 "text.bubble", active: launcher.enableOFS || launcher.gameLanguage == .english || launcher.currentPack != nil)
            card("Operation Firestorm", launcher.enableOFS && launcher.currentOFS != nil ?
                 ui.t("Active", "Включён") : ui.t("Optional", "Необязательно"),
                 "bolt.shield", active: launcher.enableOFS && launcher.currentOFS != nil)
        }
    }

    private func card(_ title: String, _ detail: String, _ symbol: String, active: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(active ? tone.mint : tone.fog)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(LauncherTypography.strong.at(13))
                Text(detail).font(LauncherTypography.body.at(12)).foregroundStyle(active ? tone.mint : tone.fog)
            }
            Spacer(minLength: 4)
            if active { Image(systemName: "checkmark.circle.fill").foregroundStyle(tone.mint).accessibilityHidden(true) }
        }.padding(12)
            .background(active ? tone.readyPanel : tone.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(active ? tone.mint.opacity(0.4) : tone.line))
            .accessibilityElement(children: .combine)
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 17) {
            header("IMPERIUM / CONTROL", ui.t("Settings", "Настройки"),
                   ui.t("Check what will be used next time you launch.", "Проверьте, что будет использовано при следующем запуске."))
            Picker(ui.t("Appearance", "Оформление"), selection: $launcher.theme) {
                ForEach(LauncherTheme.allCases) { Text($0.title(ui)).tag($0) }
            }
            .pickerStyle(.segmented).frame(maxWidth: 350)
            .help(ui.t("Changes only the launcher.", "Меняет только оформление лаунчера."))
            VStack(alignment: .leading, spacing: 8) {
                Picker(ui.t("Game controls", "Управление в игре"), selection: $launcher.controls) {
                    ForEach(ControlProfile.allCases) { Text($0.title(ui)).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth: 425)
                Text(launcher.controls.help(ui)).font(LauncherTypography.body.at(13))
                    .foregroundStyle(tone.fog).fixedSize(horizontal: false, vertical: true)
            }
            updateSection
            downloadSourcePicker
            gameSection
            languageSection.disabled(launcher.downloadingGame || launcher.downloadingOFS)
            modSection.disabled(launcher.downloadingGame || launcher.downloadingPack)
            Button(ui.t("Run first-time setup again", "Пройти первичную настройку заново")) {
                go(.welcome)
            }.buttonStyle(TacticalButton(prominent: false, tone: tone)).disabled(launcher.busy)
        }
    }

    private var updateSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label(ui.t("Updates", "Обновления"), systemImage: "arrow.clockwise.circle")
                .font(LauncherTypography.strong.at(16)).foregroundStyle(tone.ink).accessibilityAddTraits(.isHeader)
            if let installed = launcher.installedRelease {
                Text(ui.t("Installed: ", "Установлено: ") + installed)
                    .font(LauncherTypography.body.at(13)).foregroundStyle(tone.fog)
            }
            Toggle(ui.t("Automatically check at startup", "Автоматически проверять обновления при запуске"),
                   isOn: $launcher.autoUpdates).disabled(launcher.updateStatus.isInstalling)
            Picker(ui.t("Update channel", "Канал обновлений"), selection: $launcher.updateChannel) {
                Text(ui.t("Stable releases", "Только релизы")).tag(MacUpdateChannel.stable)
                Text(ui.t("Stable and previews", "Релизы и пре-релизы")).tag(MacUpdateChannel.previews)
            }.frame(maxWidth: 455).disabled(launcher.updateStatus.isInstalling || launcher.updateStatus.isWaiting)
            HStack(spacing: 10) {
                Button(ui.t("Check for updates", "Проверить обновления")) { launcher.checkForUpdates() }
                    .buttonStyle(TacticalButton(prominent: false, tone: tone)).disabled(launcher.updateStatus.busy)
                if launcher.updateStatus.busy { ProgressView().controlSize(.small) }
                if let candidate = installableUpdate, candidate.signatureAsset != nil {
                    Button(ui.t("Update and restart", "Обновить и перезапустить")) {
                        launcher.updateConfirmation = candidate
                        launcher.confirmUpdateInstall = true
                    }.buttonStyle(TacticalButton(prominent: true, tone: tone)).disabled(launcher.busy)
                }
            }
            if case .waitingForApproval = launcher.updateStatus {
                HStack(spacing: 10) {
                    Button(ui.t("Request macOS approval", "Запросить разрешение macOS")) { launcher.requestUpdateApproval() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                    Button(ui.t("Continue update", "Продолжить обновление")) { launcher.finishApprovedUpdate() }
                        .buttonStyle(TacticalButton(prominent: true, tone: tone))
                    Button(ui.t("Cancel update", "Отменить обновление")) { launcher.cancelSystemApproval() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                }.disabled(launcher.busy)
                Link(ui.t("How macOS approval works", "Как работает разрешение macOS"),
                     destination: URL(string: "https://support.apple.com/en-us/102445")!)
            }
            Text(updateMessage)
                .font(LauncherTypography.body.at(13)).foregroundStyle(tone.fog)
                .fixedSize(horizontal: false, vertical: true)
            if !launcher.updateStatus.busy && (installableUpdate?.signatureAsset == nil) {
                Link(ui.t("GitHub releases", "Релизы на GitHub"), destination: MacLauncherUpdates.releasesURL)
            }
        }
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .background(tone.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tone.line))
    }

    private var installableUpdate: MacUpdateCandidate? {
        switch launcher.updateStatus {
        case .available(let candidate), .staged(let candidate, _): return candidate
        default: return nil
        }
    }

    private var updateMessage: String {
        switch launcher.updateStatus {
        case .idle:
            return ui.t("Updates don't replace your game files or settings.", "Обновления не заменяют файлы игры и настройки.")
        case .checking:
            return ui.t("Checking GitHub…", "Проверяем GitHub…")
        case .current:
            return ui.t("No newer version on this channel.", "На этом канале нет более новой версии.")
        case .available(let candidate), .staged(let candidate, _):
            if candidate.signatureAsset == nil {
                return candidate.tag + " · " + ui.t(
                    "This release has no publisher signature for in-app installation. The installed version was not changed.",
                    "У этого релиза нет подписи издателя для установки из лаунчера. Установленная версия не изменилась.")
            }
            return ui.t("Update available: ", "Доступно обновление: ") + candidate.tag
        case .waitingForApproval(let pending):
            let help = ui.t(
                "macOS needs approval for this specific publisher-verified app. The current version stays installed. If macOS offers Open Anyway and you trust this release, approve it in Privacy & Security, then return and continue.",
                "macOS запрашивает разрешение для этой сборки с проверенной подписью издателя. Текущая версия остаётся на месте. Если macOS предлагает «Всё равно открыть» и вы доверяете выпуску, разрешите запуск в настройках «Конфиденциальность и безопасность», затем вернитесь и продолжите.")
            let missing = launcher.approvalStillMissing ? ui.t(" Approval is not confirmed or the candidate is still closing.", " Подтверждение ещё не получено или тестовый запуск ещё закрывается.") : ""
            return pending.version + " · " + help + missing
        case .installing(let candidate):
            return ui.t("Downloading and preparing ", "Скачиваем и подготавливаем ") + candidate.tag + "…"
        case .installFailed(let failure):
            switch failure {
            case .signatureMissing, .badSignature:
                return ui.t("The publisher signature could not be verified. No update was installed.",
                            "Не удалось проверить подпись издателя. Обновление не установлено.")
            case .cannotWrite:
                return ui.t("This app cannot be replaced here. Move it to a writable Applications folder and reopen it.",
                            "Здесь нельзя заменить приложение. Переместите его в доступную для записи папку «Программы» и откройте заново.")
            case .unsafeArchive, .appInvalid:
                return ui.t("The package layout, version, or code signature is invalid. No update was installed.",
                            "Структура пакета, версия или подпись приложения не прошла проверку. Обновление не установлено.")
            case .gameActive:
                return ui.t("Close other Imperium or game processes before updating.", "Закройте другие окна Imperium или игры перед обновлением.")
            case .privateData:
                return ui.t("A game data folder is inside the app. Move it outside the app before updating.",
                            "Папка с файлами игры находится внутри приложения. Перед обновлением переместите её наружу.")
            case .helperUnavailable, .systemLaunch, .rollbackFailed, .approvalMissing:
                return ui.t("The update could not be started. The installed app was not replaced.",
                            "Не удалось запустить обновление. Установленное приложение не заменено.")
            }
        case .failed(.notVersioned):
            return ui.t("This local build has no release version. Install a tagged release to use updates.",
                        "У локальной сборки нет номера релиза. Для обновлений нужна сборка с номером релиза.")
        case .failed(.unableToVerify), .failed(.invalidMetadata):
            return ui.t("Update could not be verified and was not installed. Try again later.",
                        "Не удалось проверить обновление. Оно не установлено. Попробуйте позже.")
        case .failed(.network):
            return ui.t("Couldn't reach GitHub or save the download. Check the connection and free space, then retry.",
                        "Не удалось связаться с GitHub или сохранить загрузку. Проверьте соединение и место на диске.")
        }
    }

    private var downloadSourcePicker: some View {
        Picker(ui.t("Download source", "Источник загрузки"), selection: $launcher.downloadSource) {
            ForEach(DownloadSource.allCases) { Text($0.title(ui)).tag($0) }
        }.frame(maxWidth: 350).disabled(launcher.downloadingGame || launcher.downloadingOFS)
    }

    private var gameSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Edition.allCases) { row($0) }.disabled(launcher.downloadingGame)
            HStack(spacing: 12) {
                if launcher.downloadingGame {
                    if let fraction = launcher.gameDownloadStatus?.fraction { ProgressView(value: fraction) }
                    else { ProgressView().controlSize(.small) }
                    Button(ui.t("Cancel", "Отмена")) { launcher.cancelGameDownload() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                } else {
                    if launcher.ready < 2 {
                        Button(ui.t("Download Game (1.7 GB)", "Скачать игру (1,7 ГБ)")) { launcher.downloadGame() }
                            .buttonStyle(TacticalButton(prominent: true, tone: tone)).disabled(launcher.busy)
                    } else {
                        Button(ui.t("Paths and removal", "Пути и удаление")) { launcher.showGameFiles = true }
                            .buttonStyle(TacticalButton(prominent: false, tone: tone)).disabled(launcher.busy)
                    }
                    Button(ui.t("Check files", "Проверить файлы")) { launcher.recheckFromSettings() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone)).disabled(launcher.busy)
                    Button(ui.t("Find installed copies", "Найти установленную игру")) { launcher.locate() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone)).disabled(launcher.busy)
                }
            }
        }
    }

    private var faq: some View {
        VStack(alignment: .leading, spacing: 19) {
            header("IMPERIUM / FIELD GUIDE", "FAQ",
                   ui.t("The project, the people behind it and how to play together.",
                        "О проекте, его авторах и о том, как играть вместе."))
            faqBlock(ui.t("What is Imperium?", "Что такое Imperium?"), icon: "info.circle",
                     tag: ui.t("ABOUT", "О ПРОЕКТЕ"), accent: tone.blue, wash: tone.bluePanel,
                     paragraphs: [
                        ui.t("An unofficial C&C Generals: Zero Hour port. Imperium adds a launcher and builds for Mac, Windows and Android. You need the original game data.",
                             "Неофициальный порт C&C Generals: Zero Hour. Imperium добавляет лаунчер и сборки на Mac, Windows и Android. Нужны файлы оригинальной игры."),
                        ui.t("GeneralsX provides the engine base. TheSuperHackers helped modernize it. EA published the original source. Thanks to these teams, Generals Online, and the authors of the separate Operation Firestorm mod.",
                             "GeneralsX дал основу движка, TheSuperHackers помогли обновить код, а EA опубликовала исходники оригинала. Спасибо этим командам, Generals Online и авторам отдельного мода Operation Firestorm!")
                     ])
            VStack(alignment: .leading, spacing: 11) {
                Text(ui.t("Project and contributors", "Проект и авторы"))
                    .font(LauncherTypography.strong.at(16)).foregroundStyle(tone.ink).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 205), alignment: .leading)], spacing: 12) {
                    faqLink("Imperium · GitHub", "https://github.com/dantemorrigan/the_dante-s_imperium")
                    faqLink("GeneralsX", "https://github.com/fbraz3/GeneralsX")
                    faqLink("TheSuperHackers", "https://github.com/TheSuperHackers/GeneralsGameCode")
                    faqLink(ui.t("EA source code", "Исходный код EA"), "https://github.com/electronicarts/CnC_Generals_Zero_Hour")
                    faqLink("Generals Online", "https://www.generals.online/")
                    faqLink("Operation Firestorm · ModDB", "https://www.moddb.com/mods/operation-firestorm")
                }
            }.padding(.horizontal, 4)
            faqBlock(ui.t("Can we play on different devices?", "Можно играть с разных устройств?"), icon: "desktopcomputer",
                     tag: "MAC · WINDOWS · ANDROID", accent: tone.blue, wash: tone.bluePanel,
                     paragraphs: [
                        ui.t("Yes. Use the same Imperium release, map and mod version. If you changed the simulation rate, match it too. Don't mix Imperium with the original retail client.",
                             "Да. У всех должны совпадать выпуск Imperium, карта и версия мода. Если меняли частоту симуляции, выставьте одинаковую. Не смешивайте Imperium с оригинальным клиентом.")
                     ])
            faqBlock(ui.t("Play together on the same Wi-Fi", "Игра в одной сети"), icon: "wifi",
                     tag: ui.t("NO PORT FORWARDING", "БЕЗ ПРОБРОСА ПОРТОВ"), accent: tone.mint, wash: tone.readyPanel,
                     paragraphs: [
                        ui.t("In Network, one person creates a match and everyone else joins. If the room doesn't show up, try Direct Connect with the host's local IP.",
                             "В меню «Сеть» один игрок создаёт матч, остальные заходят. Если комнаты нет в списке, попробуйте прямое подключение по локальному IP хоста.")
                     ])
            faqBlock(ui.t("Play over the internet", "Игра через интернет"), icon: "globe",
                     tag: "UDP 8086 + 8088", accent: tone.amber, wash: tone.amberPanel,
                     paragraphs: [
                        ui.t("Connect with the host's public IPv4 or invite code. If needed, forward the ports above to the host's local IP and allow the game through its firewall.",
                             "Подключайтесь по публичному IPv4 или коду приглашения. При необходимости пробросьте указанные порты на локальный IP хоста и разрешите игре входящие подключения."),
                        ui.t("An invite code does not open ports. If the host has no public IPv4 (common on mobile networks), try another host or ask the provider for a public IP.",
                             "Код не открывает порты. Если у хоста нет публичного IPv4 (часто в мобильной сети), смените хоста или запросите публичный IP у провайдера.")
                     ])
        }.frame(maxWidth: 850, alignment: .leading)
    }

    private func faqBlock(_ title: String, icon: String, tag: String, accent: Color, wash: Color,
                          paragraphs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(tag, systemImage: icon)
                .font(LauncherTypography.technical.at(12)).tracking(0.7)
                .foregroundStyle(accent).padding(.horizontal, 8).padding(.vertical, 5)
                .background(wash, in: RoundedRectangle(cornerRadius: 5))
            Text(title).font(LauncherTypography.strong.at(19))
                .foregroundStyle(tone.ink).accessibilityAddTraits(.isHeader)
            ForEach(paragraphs, id: \.self) { part in
                Text(part).font(LauncherTypography.body.at(15)).foregroundStyle(tone.fog)
                    .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(tone.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tone.line))
    }

    private func faqLink(_ title: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) { Label(title, systemImage: "arrow.up.right.square") }
            .font(LauncherTypography.strong.at(14)).foregroundStyle(tone.blue)
            .padding(.vertical, 4)
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if page.setup && page != .welcome {
                Button(ui.t("Back", "Назад")) {
                    if let previous = LauncherPage(rawValue: page.rawValue - 1) { go(previous) }
                }.buttonStyle(TacticalButton(prominent: false, tone: tone)).disabled(launcher.busy)
            }
            Text(launcher.downloadingGame ? launcher.gameDownloadStatus?.text(ui) ?? ui.t("Starting download…", "Начинаем загрузку…") :
                    launcher.downloadingOFS ? launcher.ofsDownloadStatus?.modText(ui) ?? ui.t("Starting download…", "Начинаем загрузку…") :
                    (launcher.launchFailed || !page.setup || launcher.downloadingPack ? launcher.message : ""))
                .font(LauncherTypography.body.at(12)).foregroundStyle(launcher.launchFailed ? tone.red : tone.fog)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            if page.setup {
                let skip = (page == .russian && launcher.currentPack == nil) || (page == .firestorm && launcher.currentOFS == nil)
                Button(page == .finish ? ui.t("Finish", "Финиш") : skip ? ui.t("Skip for now", "Пропустить") : ui.t("Next", "Далее")) {
                    if page == .finish {
                        launcher.completeSetup()
                        go(.home)
                    } else {
                        if page == .russian && launcher.currentPack == nil { launcher.gameLanguage = .english }
                        if page == .firestorm && launcher.currentOFS == nil { launcher.enableOFS = false }
                        if let next = LauncherPage(rawValue: page.rawValue + 1) { go(next) }
                    }
                }
                .buttonStyle(TacticalButton(prominent: page != .welcome, tone: tone))
                .disabled(launcher.busy || ((page == .files || page == .finish) && launcher.ready != 2))
            }
        }.padding(.horizontal, 22).padding(.vertical, 10).frame(minHeight: 55)
            .background(tone.base.opacity(0.94))
    }

    private func readyBlock<Actions: View>(_ title: String, subtitle: String,
                                          @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 18, weight: .semibold)).foregroundStyle(tone.mint)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(LauncherTypography.strong.at(13)).foregroundStyle(tone.mint)
                Text(subtitle).font(LauncherTypography.body.at(11)).foregroundStyle(tone.ink)
                    .lineLimit(1).truncationMode(.middle).help(subtitle)
            }
            Spacer(minLength: 8)
            actions()
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(tone.readyPanel, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tone.mint.opacity(0.65)))
    }

    private var filesSheet: some View {
        let managed = launcher.managedGameCopy
        return VStack(alignment: .leading, spacing: 14) {
            Text(ui.t("Game Files", "Файлы игры")).font(LauncherTypography.display.at(21))
            ForEach(Edition.allCases) { edition in
                if let path = launcher.checks[edition]?.directory {
                    filePath(edition.title, path: path)
                }
            }
            if let managed {
                Divider()
                ForEach(managed.folders, id: \.path) { path in
                    filePath(ui.t("Launcher download", "Скачано лаунчером"), path: path)
                }
                Text(ui.t("Only the downloaded folders can be moved to Trash. Manually selected originals, saves and language files are kept.",
                          "В Корзину можно переместить только скачанные папки. Папки оригиналов, выбранные вручную, сохранения и языковые файлы не затрагиваются."))
                    .font(.footnote).foregroundStyle(tone.fog)
            } else {
                Text(ui.t("The launcher cannot safely remove these folders. Your existing files stay in place.",
                          "Лаунчер не может безопасно удалить эти папки. Существующие файлы остаются на месте."))
                    .font(.footnote).foregroundStyle(tone.fog)
            }
            if launcher.launchFailed {
                Text(launcher.message).font(.footnote).foregroundStyle(tone.red)
            }
            HStack {
                if let managed {
                    Button(ui.t("Move Download to Trash…", "Переместить скачанное в Корзину…"), role: .destructive) {
                        launcher.pendingGameRemoval = managed
                        launcher.confirmGameRemoval = true
                    }
                    .disabled(launcher.busy)
                }
                Spacer()
                Button(ui.t("Done", "Готово")) { launcher.showGameFiles = false }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22).frame(width: 630)
        .background(tone.base)
        .onAppear { launcher.refreshGameFiles() }
        .alert(ui.t("Move downloaded folders to Trash?", "Переместить скачанные папки в Корзину?"),
               isPresented: $launcher.confirmGameRemoval, presenting: launcher.pendingGameRemoval) { copy in
            Button(ui.t("Cancel", "Отмена"), role: .cancel) {}
            Button(ui.t("Move to Trash", "В Корзину"), role: .destructive) {
                launcher.removeDownloadedGame(expected: copy)
                if !launcher.launchFailed { launcher.showGameFiles = false }
            }
        } message: { copy in
            Text(copy.folders.map(\.path).joined(separator: "\n"))
        }
    }

    private func filePath(_ title: String, path: URL) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(LauncherTypography.strong.at(12))
                Text(path.path).font(LauncherTypography.technical.at(11))
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(ui.t("Show in Finder", "Показать в Finder")) { launcher.showInFinder(path) }
        }
    }

    private var languageSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 16) {
                if !page.setup {
                    Picker(ui.t("Launcher language", "Язык лаунчера"), selection: $launcher.uiLanguage) {
                        ForEach(Language.allCases) { Text($0.name).tag($0) }
                    }
                }
                Picker(ui.t("Game language", "Язык игры"), selection: $launcher.gameLanguage) {
                    Text(Language.english.name).tag(Language.english)
                    Text(Language.russian.name).tag(Language.russian)
                }
                .disabled(launcher.downloadingPack)
                .help(ui.t("Selecting Russian uses your local pack or downloads it automatically from GitHub.",
                           "При выборе русского языка используется локальный пакет или выполняется автозагрузка с GitHub."))
            }
            if let pack = launcher.currentPack, !launcher.downloadingPack {
                readyBlock(ui.t("Russian pack installed", "Русский пакет установлен"), subtitle: pack.lastPathComponent) {
                    Button(ui.t("Unlink", "Отвязать")) { launcher.removePack() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                        .disabled(launcher.busy)
                    Button(ui.t("Choose BIG Pack", "Выбрать архив BIG")) { launcher.choosePack() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                        .disabled(launcher.busy)
                }
                .help(pack.path)
            } else {
                HStack(spacing: 9) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(ui.t("Russian game files", "Файлы русского языка"))
                            .font(LauncherTypography.strong.at(12)).foregroundStyle(tone.ink)
                        if launcher.downloadingPack {
                            Text(ui.t("Downloading from GitHub Release…", "Скачивание из GitHub Release…"))
                                .foregroundStyle(tone.amber).lineLimit(1)
                        } else if let file = launcher.savedPack {
                            Text(ui.t("Unavailable: ", "Недоступен: ") + file.lastPathComponent)
                                .foregroundStyle(tone.red).lineLimit(1).truncationMode(.middle).help(file.path)
                        } else {
                            Text(ui.t("Auto-downloads when Russian is selected, or choose a local BIG file.",
                                      "Скачивается автоматически при выборе русского, либо выберите локальный BIG."))
                                .foregroundStyle(tone.fog).lineLimit(2)
                        }
                    }
                    Spacer()
                    if launcher.downloadingPack {
                        Button(ui.t("Cancel", "Отменить")) { launcher.cancelPackDownload() }
                            .buttonStyle(TacticalButton(prominent: false, tone: tone))
                    } else {
                        Button(ui.t("Download Pack", "Скачать пакет")) { launcher.downloadPack(enableRussian: true) }
                            .buttonStyle(TacticalButton(prominent: false, tone: tone))
                            .disabled(launcher.busy)
                    }
                    if launcher.savedPack != nil {
                        Button(ui.t("Unlink", "Отвязать")) { launcher.removePack() }
                            .buttonStyle(TacticalButton(prominent: false, tone: tone))
                            .disabled(launcher.busy)
                    }
                    Button(ui.t("Choose BIG Pack", "Выбрать архив BIG")) { launcher.choosePack() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                        .disabled(launcher.busy)
                }
            }
        }.font(LauncherTypography.body.at(11)).padding(12)
            .background(tone.panel, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tone.line))
    }

    private var modSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Toggle(isOn: $launcher.enableOFS) {
                    HStack(spacing: 8) {
                        Text("Operation Firestorm")
                            .font(LauncherTypography.strong.at(13)).foregroundStyle(tone.ink)
                        Text("ALPHA 0.3.18")
                            .font(LauncherTypography.technical.at(10))
                            .foregroundStyle(tone.amber)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(tone.base, in: RoundedRectangle(cornerRadius: 4))
                    }
                }
                .toggleStyle(.checkbox)
                .disabled(launcher.busy)
                Spacer()
                if launcher.downloadingOFS {
                    if let fraction = launcher.ofsDownloadStatus?.fraction {
                        ProgressView(value: fraction).frame(width: 140)
                        Text(fraction.formatted(.percent.precision(.fractionLength(0))))
                            .monospacedDigit().foregroundStyle(tone.fog)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Button(ui.t("Cancel", "Отмена")) { launcher.cancelOFSDownload() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                } else if let ofs = launcher.currentOFS {
                    Button(ui.t("Choose Folder", "Выбрать папку")) { launcher.chooseOFSFolder() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                        .disabled(launcher.busy)
                    Button(launcher.isOFSManagedDownload
                           ? ui.t("Remove", "Удалить")
                           : ui.t("Unlink", "Отвязать")) { launcher.showModRemoval = true }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                        .disabled(launcher.busy)
                        .help(ofs.path)
                } else {
                    Button { launcher.downloadOFS() } label: {
                        Label(ui.t("Download Mod (725 MB)", "Скачать мод (725 МБ)"), systemImage: "arrow.down.circle")
                    }
                    .buttonStyle(TacticalButton(prominent: false, tone: tone))
                    .disabled(launcher.busy)
                    Button(ui.t("Choose Folder", "Выбрать папку")) { launcher.chooseOFSFolder() }
                        .buttonStyle(TacticalButton(prominent: false, tone: tone))
                        .disabled(launcher.busy)
                }
            }
            if let ofs = launcher.currentOFS, !launcher.downloadingOFS {
                HStack(spacing: 6) {
                    Image(systemName: launcher.enableOFS ? "checkmark.circle.fill" : "pause.circle.fill")
                        .foregroundStyle(launcher.enableOFS ? tone.mint : tone.fog)
                    Text(launcher.enableOFS
                         ? ui.t("Enabled — launches in English (mod has no Russian localization).",
                                "Включён — запускается на английском (у мода нет русской локализации).")
                         : ui.t("Installed and disabled — base Zero Hour will launch.",
                                "Установлен и выключен — запустится обычный Zero Hour."))
                        .foregroundStyle(launcher.enableOFS ? tone.mint : tone.fog)
                        .lineLimit(1).truncationMode(.middle).help(ofs.path)
                }
            } else if !launcher.downloadingOFS {
                Text(ui.t("Optional total conversion mod. Check the box or click Download Mod to install without modifying base game files.",
                          "Опциональный глобальный мод. Поставьте галочку или нажмите «Скачать мод» для загрузки с Яндекс Диска без изменения файлов игры."))
                    .foregroundStyle(tone.fog).lineLimit(2)
            }
        }
        .font(LauncherTypography.body.at(11)).padding(12)
        .background(launcher.enableOFS && launcher.currentOFS != nil ? tone.readyPanel : tone.panel,
                    in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(
            launcher.enableOFS && launcher.currentOFS != nil ? tone.mint.opacity(0.65) : tone.line))
    }

    private func row(_ edition: Edition) -> some View {
        let check = launcher.checks[edition] ?? .unselected
        let color: Color
        let status: String
        switch check {
        case .valid: color = tone.mint; status = ui.t("READY", "ГОТОВО")
        case .invalid: color = tone.red; status = ui.t("CHECK FOLDER", "ПРОВЕРИТЬ")
        case .unselected: color = tone.amber; status = ui.t("NEEDED", "НУЖНА ПАПКА")
        }
        return HStack(spacing: 14) {
            Text(edition.number).font(LauncherTypography.technical.at(11))
                .foregroundStyle(tone.amber).frame(width: 29, height: 32)
                .background(tone.base, in: RoundedRectangle(cornerRadius: 5))
            VStack(alignment: .leading, spacing: 5) {
                Text(edition.title).font(LauncherTypography.strong.at(14)).foregroundStyle(tone.ink)
                Text(check.detail(ui)).font(LauncherTypography.body.at(11))
                    .foregroundStyle(tone.fog).lineLimit(1).truncationMode(.middle).help(check.detail(ui))
            }.frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Circle().fill(color).frame(width: 5, height: 5)
                Text(status)
            }.font(LauncherTypography.technical.at(10)).foregroundStyle(color)
                .fixedSize()
            Button { launcher.choose(edition) } label: {
                Text(check.directory != nil ? ui.t("Change Folder", "Сменить папку") : ui.t("Choose Folder", "Выбрать папку"))
            }
            .buttonStyle(TacticalButton(prominent: false, tone: tone))
            .accessibilityLabel(ui.t("Choose folder for ", "Выбрать папку для ") + edition.title)
        }
        .padding(.horizontal, 13).padding(.vertical, 11)
        .background(tone.panel, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(tone.line))
    }
}

@MainActor private final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launcher: Launcher
    private let resumedUpdate: (folder: String, token: String)?
    init(_ extras: [String], resumedUpdate: (folder: String, token: String)? = nil) {
        launcher = Launcher(extras: extras)
        self.resumedUpdate = resumedUpdate
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 650),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Imperium Zero Hour"
        window.contentMinSize = NSSize(width: 690, height: 460)
        window.collectionBehavior.insert(.fullScreenPrimary)
        if let visible = NSScreen.main?.visibleFrame {
            window.setContentSize(NSSize(width: min(1040, visible.width - 36),
                                         height: min(650, max(460, visible.height - 70))))
        }
        let menu = NSMenu()
        let application = NSMenuItem()
        let applicationMenu = NSMenu()
        applicationMenu.addItem(withTitle: "Quit Imperium", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        application.submenu = applicationMenu
        menu.addItem(application)
        let view = NSMenuItem()
        let viewMenu = NSMenu(title: launcher.uiLanguage.t("View", "Вид"))
        let fullScreen = viewMenu.addItem(withTitle: launcher.uiLanguage.t("Toggle Full Screen", "Полноэкранный режим"),
                                         action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fullScreen.keyEquivalentModifierMask = [.control, .command]
        view.submenu = viewMenu
        menu.addItem(view)
        NSApp.mainMenu = menu
        window.titlebarAppearsTransparent = false
        window.appearance = launcher.theme.appearance
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LauncherView(launcher: launcher))
        window.center()
        launcher.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let resumedUpdate { MacUpdateInstall.markStarted(folderArgument: resumedUpdate.folder, token: resumedUpdate.token) }
        launcher.startupUpdate()
    }
    func applicationDidBecomeActive(_ notification: Notification) { launcher.refreshGameFiles() }
    func applicationWillTerminate(_ notification: Notification) {
        launcher.stopUpdateWork()
        launcher.cancelPackDownload()
        launcher.cancelGameDownload()
        launcher.cancelOFSDownload()
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { !launcher.playing }
}

@main private struct EntryPoint {
    @MainActor static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        if args.count == 3, args[0] == "--finish-launcher-update", let parent = Int32(args[2]) {
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                exit(await MacUpdateInstall.finish(args[1], parentPID: parent))
            }
            app.run()
            return
        }
        if args == ["--verify-control-profiles"] {
            let folder = URL(fileURLWithPath: "/launcher-control-smoke")
            let modern = engineArguments(generals: folder, zeroHour: folder, languagePack: nil,
                                         extras: ["-IMPERIUM-CONTROL-PROFILE", "classic", "-win"])
            let classic = engineArguments(generals: folder, zeroHour: folder, languagePack: nil,
                                          modDir: folder, controls: .classic,
                                          extras: ["-imperium-control-profile", "modern", "-win"])
            guard modern.count == 5, modern.last == "-win",
                  classic.suffix(5) == ["-imperium-control-profile", "classic", "-mod", folder.path, "-win"] else { exit(1) }
            print("Mac launcher control-profile arguments verified")
            return
        }
        if args == ["--verify-launcher-updates"] {
            guard MacLauncherUpdates.verifySelfTests() else { exit(1) }
            print("Mac launcher update version, trust and cache checks passed")
            return
        }
        if args == ["--verify-launcher-fonts"] { exit(LauncherTypography.verify() ? 0 : 1) }
        // Used by smoke QA to exercise the exact read-only ownership check used before moving data.
        if args.first == "--verify-managed-game-copy" {
            guard args.count == 3 else {
                fputs("Usage: --verify-managed-game-copy GAME_ROOT DOWNLOAD_STATUS\n", stderr); exit(2)
            }
            guard let copy = ManagedGameCopy.locate(root: URL(fileURLWithPath: args[1]),
                                                   receipt: URL(fileURLWithPath: args[2])),
                  copy.folders.allSatisfy(copy.containsOnlyOriginalFiles) else { exit(1) }
            for path in copy.folders { print(path.path) }
            return
        }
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
        // Used by smoke QA to exercise Operation Firestorm folder validation and argv isolation.
        if args.first == "--verify-ofs" {
            guard args.count == 5 else {
                fputs("Usage: --verify-ofs GENERALS ZERO_HOUR RUSSIAN_PACK.big OFS_DIR\n", stderr); exit(2)
            }
            let g = verifiedFolder(URL(fileURLWithPath: args[1]), edition: .generals)
            let z = verifiedFolder(URL(fileURLWithPath: args[2]), edition: .zeroHour)
            guard let generals = g.directory, let zeroHour = z.directory else { exit(1) }
            guard let pack = validLanguagePack(URL(fileURLWithPath: args[3])) else { exit(1) }
            guard let modDir = validOFSFolder(URL(fileURLWithPath: args[4])) else { exit(1) }
            for arg in engineArguments(generals: generals, zeroHour: zeroHour,
                                       languagePack: pack, modDir: modDir,
                                       extras: ["-mod", "/stale", "-imperium-language-pack", "/stale.big", "-win"]) {
                print(arg)
            }
            return
        }
        if MacUpdateInstall.acknowledgeApprovalIfRunning(args) { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let resumed = args.count == 3 && args[0] == "--imperium-update-resumed" ? (folder: args[1], token: args[2]) : nil
        let delegate = AppDelegate(resumed == nil ? args : [], resumedUpdate: resumed)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
