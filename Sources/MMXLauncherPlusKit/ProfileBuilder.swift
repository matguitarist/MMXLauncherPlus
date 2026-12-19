import ArchiveKit
import Foundation
import LauncherKit

/// Installs, updates in place, duplicates, backs up, and removes built `snesrecomp` profiles.
///
/// Layout per profile (`<DataFolder>/Profiles/<uuid>/`):
/// - `profile.json`: recipe version, game, install timestamp, and ROM SHA-256
/// - `game/<executableName>`: compiled arm64 binary
/// - `game/mods/preloaded/`: preloaded mod packages (`state.toml` preserved on rebuild)
/// - `game/assets/`: runtime UI assets (`recomp-ui` fonts, shaders, boxart)
/// - `game/cache/mmx-source/`: build-time Saber Zero / Project Zero caches
/// - `game/config.ini`: player configuration (preserved on rebuild)
/// - `game/mmx-password.srm` & `.bak`: battery password saves (preserved on rebuild)
/// - `game/saves/`: save states (preserved on rebuild)
public enum ProfileBuilder {
    public enum Failure: Error, Equatable, Sendable {
        case missingExecutable
        case copyFailed(String)
        case keepSavesFailed(String)
    }

    public struct Info: Codable, Equatable, Sendable {
        public var game: Game
        public var version: String
        public var installedAt: Date
        public var romSHA256: String
        /// The upstream commit it was built from, so Rebuild can build the same sources. Nil in older profiles.
        public var commit: String?

        public init(
            game: Game,
            version: String,
            installedAt: Date = .now,
            romSHA256: String = "",
            commit: String? = nil
        ) {
            self.game = game
            self.version = version
            self.installedAt = installedAt
            self.romSHA256 = romSHA256
            self.commit = commit
        }

        public static func read(from profileDir: URL) -> Info? {
            guard let data = try? Data(contentsOf: profileDir.appending(path: "profile.json")) else {
                return nil
            }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try? decoder.decode(Info.self, from: data)
        }

        public func write(to profileDir: URL) throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            try encoder.encode(self).write(to: profileDir.appending(path: "profile.json"), options: .atomic)
        }
    }

    public struct Integrity: Equatable, Sendable {
        public var hasExecutable: Bool
        public var hasModsCatalog: Bool
        public var hasAssets: Bool
        public var hasSavesFolder: Bool

        public var isPlayable: Bool { hasExecutable }

        public var missing: [String] {
            var items: [String] = []
            if !hasExecutable { items.append("executable") }
            if !hasModsCatalog { items.append("mods/preloaded") }
            if !hasAssets { items.append("assets") }
            if !hasSavesFolder { items.append("saves") }
            return items
        }
    }

    /// Names of files in `<profileDir>/game/` owned by the player and preserved across rebuilds.
    private static let preservedRootFiles = [
        "config.ini",
        "mmx-password.srm",
        "mmx-password.srm.bak",
        "last_run_report.json",
    ]

    /// Password save filenames that sit alongside the executable rather than inside `saves/`.
    public static let passwordSaveFiles = [
        "mmx-password.srm",
        "mmx-password.srm.bak",
    ]

    // MARK: - Install & Rebuild

    /// Installs a freshly built `GameBuilder.BuiltGame` into `<profileDir>/game/` and writes `profile.json`.
    @discardableResult
    public static func install(
        built: GameBuilder.BuiltGame,
        into profileDir: URL,
        info: Info? = nil
    ) throws(Failure) -> URL {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: built.executable.path) else {
            throw .missingExecutable
        }

        let parent = profileDir.deletingLastPathComponent()
        let staging = parent.appending(path: profileDir.lastPathComponent + ".partial", directoryHint: .isDirectory)
        try? fm.removeItem(at: staging)
        var finished = false
        defer { if !finished { try? fm.removeItem(at: staging) } }

        let gameDir = staging.appending(path: "game", directoryHint: .isDirectory)
        do {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            try stageBuiltFiles(built, into: gameDir, includeConfig: true)
            try fm.createDirectory(at: gameDir.appending(path: "saves", directoryHint: .isDirectory), withIntermediateDirectories: true)
            clearQuarantine(in: gameDir)

            let record = info ?? Info(game: built.recipe.game, version: built.recipe.version)
            try record.write(to: staging)

            if fm.fileExists(atPath: profileDir.path) {
                let old = parent.appending(path: profileDir.lastPathComponent + ".old", directoryHint: .isDirectory)
                try? fm.removeItem(at: old)
                _ = try fm.replaceItemAt(
                    profileDir,
                    withItemAt: staging,
                    backupItemName: old.lastPathComponent,
                    options: .withoutDeletingBackupItem
                )
                try? fm.removeItem(at: old)
            } else {
                try fm.moveItem(at: staging, to: profileDir)
            }
        } catch let failure as Failure {
            throw failure
        } catch {
            throw .copyFailed("\(error)")
        }

        finished = true
        return profileDir.appending(path: "game", directoryHint: .isDirectory)
    }

    /// Rebuilds an existing profile's `<profileDir>/game/` in place while strictly preserving
    /// `config.ini`, `mmx-password.srm`, `mmx-password.srm.bak`, `saves/`, and `mods/preloaded/state.toml`.
    /// Default `config.ini` from `built` is copied only if `config.ini` is missing in the existing profile.
    @discardableResult
    public static func update(
        built: GameBuilder.BuiltGame,
        in profileDir: URL,
        info: Info? = nil
    ) throws(Failure) -> URL {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: built.executable.path) else {
            throw .missingExecutable
        }

        let existingInfo = Info.read(from: profileDir)
        let gameDir = profileDir.appending(path: "game", directoryHint: .isDirectory)
        let staging = profileDir.appending(path: "update.partial", directoryHint: .isDirectory)
        let old = profileDir.appending(path: "previous.partial", directoryHint: .isDirectory)
        try? fm.removeItem(at: staging)
        try? fm.removeItem(at: old)
        defer { try? fm.removeItem(at: staging) }

        do {
            try fm.createDirectory(at: profileDir, withIntermediateDirectories: true)
            let hasExistingConfig = fm.fileExists(atPath: gameDir.appending(path: "config.ini").path)
            try stageBuiltFiles(built, into: staging, includeConfig: !hasExistingConfig)

            if fm.fileExists(atPath: gameDir.path) {
                if built.recipe.game.isDisc {
                    try preserveDiscState(from: gameDir, into: staging)
                } else {
                    try preservePlayerState(from: gameDir, into: staging)
                }
            } else {
                try fm.createDirectory(at: staging.appending(path: "saves", directoryHint: .isDirectory), withIntermediateDirectories: true)
            }
            clearQuarantine(in: staging)

            if fm.fileExists(atPath: gameDir.path) {
                try fm.moveItem(at: gameDir, to: old)
                do {
                    try fm.moveItem(at: staging, to: gameDir)
                } catch {
                    try? fm.moveItem(at: old, to: gameDir)
                    throw error
                }
                try? fm.removeItem(at: old)
            } else {
                try fm.moveItem(at: staging, to: gameDir)
            }

            let updatedInfo = info ?? Info(
                game: built.recipe.game,
                version: built.recipe.version,
                installedAt: existingInfo?.installedAt ?? .now,
                romSHA256: existingInfo?.romSHA256 ?? ""
            )
            try updatedInfo.write(to: profileDir)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw .copyFailed("\(error)")
        }

        return gameDir
    }

    // MARK: - Duplicate & Delete

    /// Duplicates `sourceProfileDir` into `destinationProfileDir` using `LauncherKit.ProfileFiles` and `SaveLayout.mmx`.
    public static func duplicate(from sourceProfileDir: URL, to destinationProfileDir: URL) throws {
        try ProfileFiles(.mmx).duplicate(sourceProfileDir, to: destinationProfileDir)
    }

    /// True when `<gameDir>` contains save states in `saves/` or password saves (`mmx-password.srm` / `.bak`).
    public static func hasSaves(in gameDir: URL) -> Bool {
        let fm = FileManager.default
        if ProfileFiles(.mmx).hasSaves(game: gameDir) {
            return true
        }
        return passwordSaveFiles.contains { name in
            fm.fileExists(atPath: gameDir.appending(path: name).path)
        }
    }

    /// Deletes `profileDir` (and optional `logDir` / `backupsDir`).
    /// When `keepSaves` is true and the profile has saves, moves `saves/` and copies settings/password saves
    /// into `Kept Saves/<name – date>/` via `LauncherKit.ProfileFiles`, also storing a `SaveBackup` zip beside them.
    @discardableResult
    public static func delete(
        profileDir: URL,
        keepSaves: Bool,
        keptSavesRoot: URL? = nil,
        profileName: String = "",
        backupsDir: URL? = nil,
        logDir: URL? = nil
    ) async throws(Failure) -> URL? {
        let fm = FileManager.default
        let gameDir = profileDir.appending(path: "game", directoryHint: .isDirectory)
        var keptFolder: URL?

        if keepSaves, hasSaves(in: gameDir) {
            let root = keptSavesRoot ?? profileDir.deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Kept Saves", directoryHint: .isDirectory)
            let name = profileName.isEmpty ? profileDir.lastPathComponent : profileName
            let wanted = root.appending(path: ProfileName.dated(name, date: .now), directoryHint: .isDirectory)
            do {
                let kept = try ProfileFiles(.mmx).keepSaves(game: gameDir, in: wanted)
                let keptBackups = kept.appending(path: "Backups", directoryHint: .isDirectory)
                if let backupsDir, fm.fileExists(atPath: backupsDir.path) {
                    try? fm.moveItem(at: backupsDir, to: keptBackups)
                }
                if SaveBackup(.mmx).list(in: keptBackups).isEmpty {
                    _ = try? await backupSaves(gameFolder: kept, into: keptBackups, profileName: name)
                }
                keptFolder = kept
            } catch {
                throw .keepSavesFailed(error.localizedDescription)
            }
        }

        try? fm.removeItem(at: profileDir)
        if let logDir { try? fm.removeItem(at: logDir) }
        if let backupsDir { try? fm.removeItem(at: backupsDir) }
        return keptFolder
    }

    // MARK: - Save Backups (mmx-password.srm + saves/)

    /// Zips `mmx-password.srm`, `mmx-password.srm.bak`, and all files in `saves/` into `backupsDir`
    /// using `LauncherKit.SaveBackup` with `SaveLayout.mmx`, optionally pruning older backups to `keep`.
    @discardableResult
    public static func backupSaves(
        gameFolder: URL,
        into backupsDir: URL,
        profileName: String,
        label: String? = nil,
        date: Date = .now,
        keep: Int? = nil
    ) async throws(SaveBackup.Failure) -> URL {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appending(path: "MMXSaveStage-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: staging) }

        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            var fileCount = 0

            for name in passwordSaveFiles {
                let src = gameFolder.appending(path: name)
                if fm.fileExists(atPath: src.path) {
                    try fm.copyItem(at: src, to: staging.appending(path: name))
                    fileCount += 1
                }
            }

            let savesDir = SaveLayout.mmx.saves(game: gameFolder)
            let saveItems = ((try? fm.contentsOfDirectory(atPath: savesDir.path)) ?? [])
                .filter { SaveLayout.mmx.isSave($0) }
            for name in saveItems {
                let src = savesDir.appending(path: name)
                let dst = staging.appending(path: name)
                if !fm.fileExists(atPath: dst.path) {
                    try fm.copyItem(at: src, to: dst)
                    fileCount += 1
                }
            }

            guard fileCount > 0 else {
                throw SaveBackup.Failure.noSaves
            }
        } catch let failure as SaveBackup.Failure {
            throw failure
        } catch {
            throw .failed(error.localizedDescription)
        }

        let zip = try await SaveBackup(.mmx).backup(
            saves: staging,
            into: backupsDir,
            profileName: profileName,
            label: label,
            date: date
        )
        if let keep {
            _ = try? pruneBackups(in: backupsDir, keep: keep)
        }
        return zip
    }

    /// Restores a backup zip into `gameFolder` (`mmx-password.srm*` at `<gameFolder>/`, save states into `<gameFolder>/saves/`).
    public static func restoreSaves(_ zip: URL, intoGame gameFolder: URL) async throws(SaveBackup.Failure) {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appending(path: "MMXSaveRestore-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: staging) }

        try await SaveBackup(.mmx).restore(zip, into: staging)

        do {
            let savesDir = SaveLayout.mmx.saves(game: gameFolder)
            try fm.createDirectory(at: gameFolder, withIntermediateDirectories: true)
            try fm.createDirectory(at: savesDir, withIntermediateDirectories: true)

            let entries = ((try? fm.contentsOfDirectory(atPath: staging.path)) ?? [])
                .filter { !$0.hasPrefix(".") && $0 != "__MACOSX" }

            for name in entries {
                let src = staging.appending(path: name)
                if passwordSaveFiles.contains(name) {
                    try replaceFile(src, at: gameFolder.appending(path: name))
                } else if name == SaveLayout.mmx.folder,
                          (try? src.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    let nested = ((try? fm.contentsOfDirectory(atPath: src.path)) ?? [])
                        .filter { SaveLayout.mmx.isSave($0) }
                    for item in nested {
                        try replaceFile(src.appending(path: item), at: savesDir.appending(path: item))
                    }
                } else if SaveLayout.mmx.isSave(name) {
                    try replaceFile(src, at: savesDir.appending(path: name))
                }
            }
        } catch {
            throw .failed(error.localizedDescription)
        }
    }

    /// Lists dated save backups in `backupsDir`, newest first.
    public static func listBackups(in backupsDir: URL) -> [SaveBackup.Backup] {
        SaveBackup(.mmx).list(in: backupsDir)
    }

    /// Keeps the newest `keep` backups in `backupsDir` and deletes the rest.
    @discardableResult
    public static func pruneBackups(in backupsDir: URL, keep: Int) throws -> [SaveBackup.Backup] {
        try BackupFolder(root: backupsDir, disposal: .delete).prune(keep: keep)
    }

    // MARK: - Size & Integrity

    /// Checks whether a profile directory holds a runnable game layout.
    public static func integrity(of profileDir: URL, game: Game) -> Integrity {
        let fm = FileManager.default
        let gameDir = profileDir.appending(path: "game", directoryHint: .isDirectory)
        return Integrity(
            hasExecutable: fm.isExecutableFile(atPath: gameDir.appending(path: game.executableName).path),
            hasModsCatalog: fm.fileExists(atPath: gameDir.appending(path: game.isDisc ? "mods/bundled" : "mods/preloaded").path),
            hasAssets: fm.fileExists(atPath: gameDir.appending(path: "assets").path),
            hasSavesFolder: fm.fileExists(atPath: SaveLayout.mmx.saves(game: gameDir).path)
        )
    }

    /// Total bytes used on disk by `profileDir`.
    public static func profileSize(at profileDir: URL) -> Int64 {
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(
            at: profileDir,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsPackageDescendants]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? values.fileSize ?? 0)
        }
        return total
    }

    // MARK: - Helpers

    private static func stageBuiltFiles(
        _ built: GameBuilder.BuiltGame,
        into gameDir: URL,
        includeConfig: Bool
    ) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: gameDir, withIntermediateDirectories: true)

        // A PlayStation port's staged folder is the game folder as it is.
        if built.recipe.game.isDisc {
            for item in try fm.contentsOfDirectory(at: built.root, includingPropertiesForKeys: nil) {
                try fm.copyItem(at: item, to: gameDir.appending(path: item.lastPathComponent))
            }
            return
        }

        let execName = built.executable.lastPathComponent
        try fm.copyItem(at: built.executable, to: gameDir.appending(path: execName))

        for item in (try? fm.contentsOfDirectory(at: built.root, includingPropertiesForKeys: nil)) ?? []
        where item.pathExtension == "dylib" {
            try fm.copyItem(at: item, to: gameDir.appending(path: item.lastPathComponent))
        }

        let modsOrigin = built.modsPreloaded
            ?? optionalExistingDirectory(built.root.appending(path: "mods/preloaded", directoryHint: .isDirectory))
        if let modsOrigin, fm.fileExists(atPath: modsOrigin.path) {
            let dst = gameDir.appending(path: "mods/preloaded", directoryHint: .isDirectory)
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: modsOrigin, to: dst)
        }

        let assetsOrigin = built.assets
            ?? optionalExistingDirectory(built.root.appending(path: "assets", directoryHint: .isDirectory))
        if let assetsOrigin, fm.fileExists(atPath: assetsOrigin.path) {
            try fm.copyItem(at: assetsOrigin, to: gameDir.appending(path: "assets", directoryHint: .isDirectory))
        }

        let cacheOrigin = built.mmxSourceCache
            ?? optionalExistingDirectory(built.root.appending(path: "cache/mmx-source", directoryHint: .isDirectory))
        if let cacheOrigin, fm.fileExists(atPath: cacheOrigin.path) {
            let dst = gameDir.appending(path: "cache/mmx-source", directoryHint: .isDirectory)
            try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: cacheOrigin, to: dst)
        }

        if includeConfig {
            let configOrigin = built.configINI
                ?? optionalExistingFile(built.root.appending(path: "config.ini"))
            if let configOrigin, fm.fileExists(atPath: configOrigin.path) {
                try fm.copyItem(at: configOrigin, to: gameDir.appending(path: "config.ini"))
            }
        }
    }

    private static func preservePlayerState(from oldGame: URL, into newGame: URL) throws {
        let fm = FileManager.default

        // Preserve saves/ directory in full.
        let oldSaves = SaveLayout.mmx.saves(game: oldGame)
        let newSaves = SaveLayout.mmx.saves(game: newGame)
        if fm.fileExists(atPath: oldSaves.path) {
            try? fm.removeItem(at: newSaves)
            try fm.copyItem(at: oldSaves, to: newSaves)
        } else {
            try fm.createDirectory(at: newSaves, withIntermediateDirectories: true)
        }

        // Preserve logs/ directory if present.
        let oldLogs = oldGame.appending(path: "logs", directoryHint: .isDirectory)
        let newLogs = newGame.appending(path: "logs", directoryHint: .isDirectory)
        if fm.fileExists(atPath: oldLogs.path) {
            try? fm.removeItem(at: newLogs)
            try fm.copyItem(at: oldLogs, to: newLogs)
        }

        // Preserve config.ini, mmx-password.srm, mmx-password.srm.bak, last_run_report.json.
        for name in preservedRootFiles {
            let src = oldGame.appending(path: name)
            let dst = newGame.appending(path: name)
            if fm.fileExists(atPath: src.path) {
                try? fm.removeItem(at: dst)
                try fm.copyItem(at: src, to: dst)
            }
        }

        // Preserve crash files left in the game folder.
        for name in (try? fm.contentsOfDirectory(atPath: oldGame.path)) ?? []
        where GameReport.report.isCrashFile(name) {
            let src = oldGame.appending(path: name)
            let dst = newGame.appending(path: name)
            try? fm.removeItem(at: dst)
            try fm.copyItem(at: src, to: dst)
        }

        // Strictly preserve mods/preloaded/state.toml over any default shipped in the new build.
        let oldState = oldGame.appending(path: "mods/preloaded/state.toml")
        if fm.fileExists(atPath: oldState.path) {
            let newState = newGame.appending(path: "mods/preloaded/state.toml")
            try fm.createDirectory(at: newState.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.removeItem(at: newState)
            try fm.copyItem(at: oldState, to: newState)
        }
    }

    /// Keeps everything the port or the player added to the game folder: memory cards, settings.toml, keybinds.ini,
    /// installed mods. The build's own files come from the new build, except the two the port's menu also writes.
    private static func preserveDiscState(from oldGame: URL, into newGame: URL) throws {
        let fm = FileManager.default
        func keep(_ name: String, replacing: Bool) throws {
            let old = oldGame.appending(path: name), new = newGame.appending(path: name)
            guard fm.fileExists(atPath: old.path), replacing || !fm.fileExists(atPath: new.path) else { return }
            try? fm.removeItem(at: new)
            try fm.copyItem(at: old, to: new)
        }
        for name in ["input.ini", "mods/state.toml"] { try keep(name, replacing: true) }
        for name in try fm.contentsOfDirectory(atPath: oldGame.path) { try keep(name, replacing: false) }
        try keep("mods/installed", replacing: false)
        try fm.createDirectory(at: SaveLayout.mmx.saves(game: newGame), withIntermediateDirectories: true)
    }

    private static func replaceFile(_ source: URL, at destination: URL) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            let temp = destination.deletingLastPathComponent().appending(path: ".\(destination.lastPathComponent).tmp-\(UUID().uuidString)")
            try? fm.removeItem(at: temp)
            try fm.copyItem(at: source, to: temp)
            _ = try fm.replaceItemAt(destination, withItemAt: temp)
        } else {
            try fm.copyItem(at: source, to: destination)
        }
    }

    private static func optionalExistingDirectory(_ url: URL) -> URL? {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue ? url : nil
    }

    private static func optionalExistingFile(_ url: URL) -> URL? {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && !isDir.boolValue ? url : nil
    }

    private static func clearQuarantine(in folder: URL) {
        let paths = [folder.path] + (FileManager.default.subpaths(atPath: folder.path) ?? []).map { folder.path + "/" + $0 }
        for path in paths {
            removexattr(path, "com.apple.quarantine", XATTR_NOFOLLOW)
        }
    }
}
