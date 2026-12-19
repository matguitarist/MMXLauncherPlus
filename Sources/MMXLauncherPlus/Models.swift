import AppTestKit
import FileKit
import Foundation
import LogKit
import MMXLauncherPlusKit
import SwiftData

/// Where a verified ROM lives on disk or inside an archive.
nonisolated enum RomSourceKind: String, Codable, Sendable {
    case file
    case zip
    case sevenZip = "7z"
    case cue
    case bin
    case chd

    init(_ kind: ROMCheck.Kind) {
        switch kind {
        case .file: self = .file
        case .zip: self = .zip
        case .sevenZip: self = .sevenZip
        case .cue: self = .cue
        case .bin: self = .bin
        case .chd: self = .chd
        }
    }

    var badgeLabel: String {
        switch self {
        case .file: ".sfc"
        case .zip: ".zip"
        case .sevenZip: ".7z"
        case .cue: ".cue"
        case .bin: ".bin"
        case .chd: ".chd"
        }
    }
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

/// The player's own `.sfc`/`.smc` ROM or PlayStation disc, checked and remembered where it is. Never copied permanently.
@Model
final class RomSource {
    var gameRaw: String = Game.x1.rawValue
    var path: String
    var bookmark: Data?
    var kindRaw: String
    var member: String
    var sha256: String
    var crc32Value: Int64 = 0
    var hasCopierHeader: Bool = false
    var checkedAt: Date = Date.now

    init(
        game: Game,
        url: URL,
        kind: RomSourceKind,
        member: String = "",
        sha256: String,
        crc32: UInt32 = 0,
        hasCopierHeader: Bool = false,
        bookmark: Data? = nil
    ) {
        gameRaw = game.rawValue
        path = url.path
        self.bookmark = bookmark ?? Self.makeBookmark(for: url)
        kindRaw = kind.rawValue
        self.member = member
        self.sha256 = sha256
        crc32Value = Int64(crc32 == 0 ? game.expectedCRC32 : crc32)
        self.hasCopierHeader = hasCopierHeader
    }

    convenience init(rom: ROMCheck.VerifiedROM, bookmark: Data? = nil) {
        self.init(
            game: rom.game,
            url: rom.url,
            kind: RomSourceKind(rom.kind),
            member: rom.member,
            sha256: rom.sha256,
            crc32: rom.crc32,
            hasCopierHeader: rom.hasCopierHeader,
            bookmark: bookmark
        )
    }

    nonisolated static func makeBookmark(for url: URL) -> Data? {
        (try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData(options: .minimalBookmark))
    }

    var url: URL {
        if let bookmark {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) {
                return resolved
            }
            if let resolved = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale) {
                return resolved
            }
        }
        return URL(fileURLWithPath: path)
    }

    var name: String { url.lastPathComponent }
    var game: Game { Game(rawValue: gameRaw) ?? .x1 }
    var kind: RomSourceKind { RomSourceKind(rawValue: kindRaw) ?? .file }
    var crc32: UInt32 { crc32Value > 0 ? UInt32(truncatingIfNeeded: crc32Value) : game.expectedCRC32 }
    var crc32Hex: String { String(format: "%08X", crc32) }
    var shortSHA256: String { String(sha256.prefix(8)) }
}

enum WelcomeState: Equatable {
    case empty
    case checking(String)
    case failed(ROMCheck.Problem, String)
    case ready
}

struct CrossGameNotice: Equatable {
    let savedGame: Game
    let pageGame: Game
    let fileName: String
}

extension ROMCheck.Problem {
    /// Player-facing explanation shown inside `RomDropZone`.
    var message: String {
        switch self {
        case .notROM:
            return String(localized: "This isn’t a SNES ROM. Choose a .sfc, .smc, .zip, or .7z file.")
        case .unreadable:
            return String(localized: "Unable to read this file. It may be damaged or inaccessible.")
        case .archiveWithoutROM:
            return String(localized: "This archive has no .sfc or .smc file in it.")
        case .archiveWithSeveralROMs:
            return String(localized: "This archive holds more than one ROM. Choose an archive with a single .sfc or .smc file.")
        case .wrongSize:
            return String(localized: "This file is the wrong size for a SNES ROM.")
        case .discArchive:
            return String(localized: "The game reads its disc while you play, so an archive can’t be used. Unpack it, then choose the .chd, .cue, or .bin.")
        case .notDisc:
            return String(localized: "This isn’t a PlayStation disc. Choose a .chd, .cue, or .bin file.")
        case .badCue:
            return String(localized: "This .cue file can’t be read. Choose the .bin beside it instead.")
        case .binMissing(let name):
            return String(localized: "This .cue file needs “\(name)” beside it, and it isn’t there.")
        case .discNotRaw:
            return String(localized: "This copy of the disc leaves out its movies and voices (2048-byte sectors, as in an .iso). Use a .chd or .bin made from the full disc.")
        case .otherDisc(let serial):
            return String(localized: "This disc is \(serial), not the USA release of Mega Man X4, X5, or X6.")
        case .wrongDisc(let game, let sha256, let isFirstRevision):
            if isFirstRevision {
                return String(localized: "This is \(game.displayName) v1.0, whatever the file’s name says. The port only works with v1.1.")
            }
            return String(localized: "This \(game.displayName) disc isn’t the supported copy (SHA-256 \(String(sha256.prefix(8)))). The port needs an unmodified \(game.romTitle).")
        case .noSpace(let bytes):
            return String(localized: "Unpacking this CHD needs \(bytes.formatted(.byteCount(style: .file).locale(.app))) free in the data folder.")
        case .cannotWrite:
            return String(localized: "The CHD couldn’t be unpacked into the data folder.")
        case .otherGame(let title, let sha256, let crc32):
            let short = String(sha256.prefix(8))
            let crc = String(format: "%08X", crc32)
            return String(localized: "This is “\(title)” (SHA-256 \(short), CRC32 \(crc)), not Mega Man X, X2, or X3.")
        case .wrongRevisionOrPatched(let game, let title, let sha256, let crc32, let reason):
            let short = String(sha256.prefix(8))
            let crc = String(format: "%08X", crc32)
            switch reason {
            case .otherRevision:
                return String(localized: "This “\(title)” ROM isn’t the supported revision. MMX Launcher Plus needs \(game.romTitle) (SHA-256 \(short), CRC32 \(crc)).")
            case .otherRegion:
                return String(localized: "This “\(title)” ROM is from another region. MMX Launcher Plus needs \(game.romTitle) (SHA-256 \(short), CRC32 \(crc)).")
            case .patched:
                return String(localized: "This “\(title)” ROM appears patched or modified. Use an unmodified \(game.romTitle) copy (SHA-256 \(short), CRC32 \(crc)).")
            }
        }
    }

    var logSummary: String {
        switch self {
        case .notROM: "not a SNES ROM"
        case .unreadable: "unreadable file"
        case .archiveWithoutROM: "archive has no .sfc or .smc"
        case .archiveWithSeveralROMs: "archive holds multiple ROMs"
        case .wrongSize: "wrong file size"
        case .discArchive: "disc in an archive"
        case .notDisc: "not a PlayStation disc"
        case .badCue: "unreadable .cue"
        case .binMissing(let name): "missing \(name)"
        case .discNotRaw: "2048-byte sectors"
        case .otherDisc(let serial): "other disc \(serial)"
        case .wrongDisc(let game, let sha256, let isFirstRevision):
            "\(game.shortName) disc mismatch (sha256=\(sha256)\(isFirstRevision ? ", v1.0" : ""))"
        case .noSpace(let bytes): "needs \(bytes) bytes free"
        case .cannotWrite: "couldn't write the unpacked disc"
        case .otherGame(let title, let sha256, let crc32):
            "other game \"\(title)\" (sha256=\(sha256.prefix(8)) crc32=\(String(format: "%08X", crc32)))"
        case .wrongRevisionOrPatched(let game, let title, let sha256, let crc32, let reason):
            "\(game.shortName) mismatch [\(reason)] \"\(title)\" (sha256=\(sha256.prefix(8)) crc32=\(String(format: "%08X", crc32)))"
        }
    }
}

extension BuildTools.BuildToolsError {
    /// Player-facing explanation shown when preparing or checking build tools fails.
    var message: String {
        switch self {
        case .missingCommandLineTools:
            return String(localized: "MMX Launcher Plus needs Apple’s Command Line Tools (clang and git). Run xcode-select --install in Terminal, then try again.")
        case .missingCargo:
            return String(localized: "MMX Launcher Plus needs Rust and Cargo to build snesrecomp-analyze. Install Rust from rustup.rs, then try again.")
        case .pathContainsSpace:
            return String(localized: "The build tools folder’s path has a space in it, which CMake and Ninja can’t use.")
        case .timedOut(let tool):
            return String(localized: "Downloading \(tool) timed out. Check your connection. If a firewall such as LuLu or Little Snitch asks, allow MMX Launcher Plus, then try again.")
        case .downloadFailed(let tool, _):
            return String(localized: "Downloading \(tool) failed. Check your connection and try again.")
        case .checksumMismatch(let tool):
            return String(localized: "The download of \(tool) didn’t match its SHA-256 checksum. Try again.")
        case .extractionFailed(let tool, _):
            return String(localized: "Unpacking \(tool) failed. Show Log has the details.")
        }
    }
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
    /// CHDs unpacked for the PlayStation games, one folder per game.
    static var discs: URL { url.appending(path: "Discs", directoryHint: .isDirectory) }
    static var logs: URL { url.appending(path: "Logs", directoryHint: .isDirectory) }
    static var backupsRoot: URL { url.appending(path: "Backups", directoryHint: .isDirectory) }
    static var recipeUpdateCache: URL { url.appending(path: "recipe-updates.json") }

    static var isMissing: Bool {
        guard let chosen else { return false }
        return !FileManager.default.fileExists(atPath: chosen.path)
    }

    static func setLocation(_ url: URL) {
        if Store.isOverridden {
            testLocation = url
        } else if url.standardizedFileURL == defaultURL.standardizedFileURL {
            UserDefaults.standard.removeObject(forKey: defaultsKey)
        } else {
            UserDefaults.standard.set(url.path, forKey: defaultsKey)
        }
    }

    static func keeping(for source: URL) -> Set<String> {
        FolderMove.databaseFiles(store: Store.url, in: source)
    }

    static func size() -> Int64 {
        let folder = url
        return FolderMove.size(of: folder, excluding: keeping(for: folder))
    }

    /// Where local `snesrecomp` toolchains, caches, and temporary build trees live.
    static var buildRoot: URL {
        if Store.isOverridden {
            return url.deletingLastPathComponent().appending(path: url.lastPathComponent + "-build", directoryHint: .isDirectory)
        }
        return BuildTools.root(
            caches: URL.cachesDirectory.appending(path: "MMXLauncherPlus", directoryHint: .isDirectory),
            temporary: FileManager.default.temporaryDirectory.appending(path: "MMXLauncherPlus", directoryHint: .isDirectory)
        )
    }

    static var tools: URL { buildRoot.appending(path: "Tools", directoryHint: .isDirectory) }

    /// Private mode-700 root for temporary unpacked `.zip`/`.7z` ROMs.
    static var runROM: URL {
        let folder = Store.isOverridden
            ? url.appending(path: "RunROM", directoryHint: .isDirectory)
            : URL.cachesDirectory.appending(path: "MMXLauncherPlus/RunROM", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return folder
    }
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
