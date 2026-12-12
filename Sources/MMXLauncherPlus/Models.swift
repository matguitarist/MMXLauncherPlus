import AppTestKit
import Foundation
import LogKit
import MMXLauncherPlusKit
import SwiftData

/// Where a verified ROM lives on disk or inside an archive.
enum RomSourceKind: String, Codable, Sendable {
    case file
    case zip
    case sevenZip = "7z"
}

/// One built copy of a Mega Man X game with its own saves, `config.ini`, and mods.
@Model
final class Profile {
    var uuid: UUID = UUID()
    var gameRaw: String = Game.x1.rawValue
    var name: String
    var gameVersion: String
    var installedAt: Date = Date.now
    var lastPlayedAt: Date?
    var playTime: Double = 0

    init(name: String, gameVersion: String, game: Game = .x1) {
        self.name = name
        self.gameVersion = gameVersion
        gameRaw = game.rawValue
    }

    var game: Game { Game(rawValue: gameRaw) ?? .x1 }

    var folder: URL { DataFolder.profiles.appending(path: uuid.uuidString, directoryHint: .isDirectory) }
    var gameFolder: URL { folder.appending(path: "game", directoryHint: .isDirectory) }
    var executable: URL { gameFolder.appending(path: game.executableName) }
    var savesFolder: URL { gameFolder.appending(path: "saves", directoryHint: .isDirectory) }
    var passwordSaveFile: URL { gameFolder.appending(path: "mmx-password.srm") }
}

/// The player's own `.sfc`/`.smc` ROM, checked and remembered where it is. Never copied permanently.
@Model
final class RomSource {
    var gameRaw: String = Game.x1.rawValue
    var path: String
    var bookmark: Data?
    var kindRaw: String
    var member: String
    var sha256: String
    var hasCopierHeader: Bool = false
    var checkedAt: Date = Date.now

    init(
        game: Game,
        url: URL,
        kind: RomSourceKind,
        member: String = "",
        sha256: String,
        hasCopierHeader: Bool = false
    ) {
        gameRaw = game.rawValue
        path = url.path
        bookmark = try? url.bookmarkData(options: .minimalBookmark)
        kindRaw = kind.rawValue
        self.member = member
        self.sha256 = sha256
        self.hasCopierHeader = hasCopierHeader
    }

    var url: URL {
        if let bookmark {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) {
                return resolved
            }
        }
        return URL(fileURLWithPath: path)
    }

    var name: String { url.lastPathComponent }
    var game: Game { Game(rawValue: gameRaw) ?? .x1 }
    var kind: RomSourceKind { RomSourceKind(rawValue: kindRaw) ?? .file }
}

nonisolated enum DataFolder {
    static let defaultsKey = "dataFolder"
    nonisolated(unsafe) static var testLocation: URL?

    static var defaultURL: URL {
        Store.isOverridden
            ? Store.url.deletingLastPathComponent().appending(path: Store.url.deletingPathExtension().lastPathComponent + "-data", directoryHint: .isDirectory)
            : URL.applicationSupportDirectory.appending(path: "MMXLauncherPlus", directoryHint: .isDirectory)
    }

    private static var chosen: URL? {
        Store.isOverridden ? testLocation : UserDefaults.standard.string(forKey: defaultsKey).map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    static var url: URL {
        let base = chosen ?? defaultURL
        if chosen == nil || FileManager.default.fileExists(atPath: base.deletingLastPathComponent().path) {
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: chosen == nil)
        }
        return base
    }

    static var profiles: URL { url.appending(path: "Profiles", directoryHint: .isDirectory) }
    static var logs: URL { url.appending(path: "Logs", directoryHint: .isDirectory) }
    static var backupsRoot: URL { url.appending(path: "Backups", directoryHint: .isDirectory) }
}

nonisolated enum Store {
    static var isOverridden: Bool { TestRun.isTestRun() }

    static var url: URL {
        if let test = TestRun.store() { return test }
        let dir = URL.applicationSupportDirectory.appending(path: "MMXLauncherPlus", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "MMXLauncherPlus.store")
    }

    static func makeContainer() -> ModelContainer {
        do {
            return try ModelContainer(for: Profile.self, RomSource.self, configurations: ModelConfiguration(url: url))
        } catch {
            fatalError("Could not open the database at \(url.path): \(error)")
        }
    }

    static var logURL: URL {
        isOverridden ? url.deletingPathExtension().appendingPathExtension("log") : LogStore.defaultFileURL(app: "MMXLauncherPlus")
    }

    @MainActor static let log = LogStore(fileURL: logURL)
}
