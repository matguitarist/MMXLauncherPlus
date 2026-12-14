import ArchiveKit
import Foundation
import LauncherKit

/// Prepares a verified ROM for launching a built `snesrecomp` profile and manages launch arguments / `rom.cfg`.
///
/// Plain unheadered `.sfc`/`.smc` files are passed in place; `.zip`/`.7z` archives (or headered files)
/// are unpacked into a private mode-700 `LauncherKit.TemporaryROM` folder removed on exit and at startup.
public enum GameLaunch {
    public enum ROMProblem: Error, Equatable, Sendable {
        case missing
        case changed
        case unwritable
    }

    public struct ROM: Equatable, Sendable {
        public var url: URL
        public var game: Game
        public var kind: ROMCheck.Kind
        public var member: String
        public var sha256: String

        public init(
            url: URL,
            game: Game,
            kind: ROMCheck.Kind,
            member: String = "",
            sha256: String
        ) {
            self.url = url
            self.game = game
            self.kind = kind
            self.member = member
            self.sha256 = sha256
        }
    }

    public static let romConfigFilename = "rom.cfg"

    /// Returns `<profileDir>/game/`.
    public static func gameDirectory(in profileDir: URL) -> URL {
        profileDir.appending(path: "game", directoryHint: .isDirectory)
    }

    /// Returns `<profileDir>/game/<executableName>`.
    public static func executableURL(in profileDir: URL, game: Game) -> URL {
        gameDirectory(in: profileDir).appending(path: game.executableName)
    }

    /// CLI arguments passed to `snesrecomp` when launching a profile.
    public static func arguments(rom: URL, config: URL? = nil, extra: [String] = []) -> [String] {
        var args = ["--rom", rom.path]
        if let config {
            args += ["--config", config.path]
        }
        return args + extra
    }

    /// Writes `<gameDir>/rom.cfg` with the resolved ROM path (mode 0600) so `snesrecomp` builds
    /// that look for `rom.cfg` beside the executable also find the verified ROM.
    public static func writeRomConfig(rom: URL, in gameDir: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: gameDir, withIntermediateDirectories: true)
        let cfg = gameDir.appending(path: romConfigFilename)
        try (rom.path + "\n").write(to: cfg, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cfg.path)
    }

    /// Removes `<gameDir>/rom.cfg` on exit or before a new launch so no stale ROM path remains on disk.
    public static func removeRomConfig(in gameDir: URL) {
        try? FileManager.default.removeItem(at: gameDir.appending(path: romConfigFilename))
    }

    /// Removes any leftover `rom-<UUID>` folders under `root` left behind by a crash or forced quit.
    public static func removeLeftoverROMs(in root: URL) {
        TemporaryROM.removeLeftovers(in: root)
    }

    /// Prepares the ROM for one run, verifying its SHA-256 against `rom.sha256`.
    /// Plain unheadered `.sfc`/`.smc` files are returned in place; `.zip`/`.7z` or 512-byte copier-headered
    /// ROMs are unpacked into a mode-700 `TemporaryROM` folder under `root`.
    public static func prepareROM(_ rom: ROM, root: URL) async throws(ROMProblem) -> TemporaryROM {
        let fm = FileManager.default
        guard fm.fileExists(atPath: rom.url.path) else {
            throw .missing
        }

        switch rom.kind {
        case .file:
            guard let data = try? Data(contentsOf: rom.url, options: .mappedIfSafe) else {
                throw .missing
            }
            let hasHeader = data.count % 1024 == 512
            let body = hasHeader ? data.dropFirst(512) : data[...]
            guard ROMCheck.sha256(of: body) == rom.sha256 else {
                throw .changed
            }
            if !hasHeader {
                return .inPlace(rom.url)
            }
            do {
                return try TemporaryROM.write(Data(body), name: rom.game.romFilename, root: root)
            } catch {
                throw .unwritable
            }

        case .zip, .sevenZip:
            let member = try await resolveArchiveMember(rom)
            let bytes: Data
            do {
                bytes = switch rom.kind {
                case .file: Data()
                case .zip: try await Zip.read(member, from: rom.url, limit: ROMCheck.maxBytes)
                case .sevenZip: try await AnyArchive.read(member, from: rom.url, limit: ROMCheck.maxBytes)
                }
            } catch {
                throw .missing
            }
            let hasHeader = bytes.count % 1024 == 512
            let body = hasHeader ? bytes.dropFirst(512) : bytes[...]
            guard ROMCheck.sha256(of: body) == rom.sha256 else {
                throw .changed
            }
            do {
                return try TemporaryROM.write(Data(body), name: rom.game.romFilename, root: root)
            } catch {
                throw .unwritable
            }
        }
    }

    private static func resolveArchiveMember(_ rom: ROM) async throws(ROMProblem) -> String {
        if !rom.member.isEmpty {
            return rom.member
        }
        let entries: [String]
        do {
            entries = switch rom.kind {
            case .file: []
            case .zip: try Zip.names(rom.url)
            case .sevenZip: try await AnyArchive.names(rom.url)
            }
        } catch {
            throw .missing
        }
        let romEntries = entries.filter { entry in
            guard !entry.hasSuffix("/"), !entry.hasPrefix("__MACOSX/") else { return false }
            let ext = (entry as NSString).pathExtension.lowercased()
            return ROMCheck.romExtensions.contains(ext)
        }
        guard romEntries.count == 1 else {
            throw .changed
        }
        return romEntries[0]
    }
}
