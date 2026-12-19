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

    /// CLI arguments for a `psxrecomp` port. Its own menu holds the display, sound, controls, mods and memory card settings.
    public static func discArguments(disc: URL, menu: Bool, extra: [String] = []) -> [String] {
        [menu ? "--launcher" : "--no-launcher", "--game", "game.toml", "--disc", disc.path] + extra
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

    // MARK: - Donor ROM Wiring (X2 & X3 for X1 Mods)

    /// Active donor ROM allocations and `state.toml` restore instructions for one X1 launch.
    public struct DonorSession: Sendable {
        public static let empty = DonorSession()

        public var temporaryROMs: [TemporaryROM]
        public var wiredResources: [String: String]
        public var restoreResources: [String: String?]
        public var failures: [Game: ROMProblem]

        public init(
            temporaryROMs: [TemporaryROM] = [],
            wiredResources: [String: String] = [:],
            restoreResources: [String: String?] = [:],
            failures: [Game: ROMProblem] = [:]
        ) {
            self.temporaryROMs = temporaryROMs
            self.wiredResources = wiredResources
            self.restoreResources = restoreResources
            self.failures = failures
        }

        /// Discards any temporary unpacked donor ROM folders and restores temporary `state.toml` entries.
        public func cleanup(in gameDir: URL) {
            for rom in temporaryROMs {
                rom.discard()
            }
            if !restoreResources.isEmpty {
                try? ModState.setSharedResources(restoreResources, in: ModState.file(in: gameDir))
            }
        }
    }

    /// True when `path` resides inside `root` (accounting for `/tmp` vs `/private/tmp` symlinks).
    public static func isPath(_ path: String, inside root: URL) -> Bool {
        func variants(_ p: String) -> [String] {
            let std = URL(fileURLWithPath: p).standardizedFileURL.path
            let res = URL(fileURLWithPath: p).resolvingSymlinksInPath().standardizedFileURL.path
            var all = [std, res]
            for base in [std, res] {
                if base.hasPrefix("/private/tmp/") || base == "/private/tmp" {
                    all.append(String(base.dropFirst("/private".count)))
                }
                if base.hasPrefix("/private/var/") || base == "/private/var" {
                    all.append(String(base.dropFirst("/private".count)))
                }
            }
            return all
        }

        let candidates = variants(path)
        let bases = variants(root.path)
        return candidates.contains { candidate in
            bases.contains { base in
                candidate == base || candidate.hasPrefix(base.hasSuffix("/") ? base : base + "/")
            }
        }
    }

    /// Prepares a donor ROM (`.x2` or `.x3`) for X1 mods.
    /// Plain `.sfc`/`.smc` files are verified and passed in place; `.zip`/`.7z` archives are unpacked
    /// into a private mode-700 `TemporaryROM` folder under `root`.
    public static func prepareDonorROM(_ rom: ROM, root: URL) async throws(ROMProblem) -> TemporaryROM {
        guard rom.game.sharedResourceKey != nil else {
            throw .changed
        }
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
            if !rom.sha256.isEmpty {
                guard ROMCheck.sha256(of: body) == rom.sha256 else {
                    throw .changed
                }
            }
            return .inPlace(rom.url)

        case .zip, .sevenZip:
            return try await prepareROM(rom, root: root)

        case .cue, .bin, .chd:
            throw .changed
        }
    }

    /// Prepares verified X2 and X3 donor ROMs and wires `megaman-x.source.x2` / `megaman-x.source.x3`
    /// into `<gameDir>/mods/preloaded/state.toml` when launching an X1 profile.
    public static func prepareDonorROMs(
        _ donors: [ROM],
        for game: Game,
        in gameDir: URL,
        temporaryRoot: URL
    ) async throws -> DonorSession {
        guard game == .x1 else { return .empty }
        let candidates = donors
            .filter { $0.game.sharedResourceKey != nil }
            .sorted { $0.game.rawValue < $1.game.rawValue }
        guard !candidates.isEmpty else { return .empty }

        let stateURL = ModState.file(in: gameDir)
        let previous = ModState.sharedResources(in: stateURL)

        var temporaryROMs: [TemporaryROM] = []
        var updates: [String: String?] = [:]
        var wired: [String: String] = [:]
        var restores: [String: String?] = [:]
        var failures: [Game: ROMProblem] = [:]

        for donor in candidates {
            guard let key = donor.game.sharedResourceKey else { continue }
            do {
                let prepared = try await prepareDonorROM(donor, root: temporaryRoot)
                temporaryROMs.append(prepared)
                updates[key] = prepared.url.path
                wired[key] = prepared.url.path

                if prepared.folder != nil || isPath(prepared.url.path, inside: temporaryRoot) {
                    if let prev = previous[key], !isPath(prev, inside: temporaryRoot) {
                        restores[key] = prev
                    } else {
                        restores[key] = Optional<String>.none
                    }
                }
            } catch {
                failures[donor.game] = error
            }
        }

        if !updates.isEmpty {
            do {
                try ModState.setSharedResources(updates, in: stateURL)
            } catch {
                for temp in temporaryROMs {
                    temp.discard()
                }
                throw error
            }
        }

        return DonorSession(
            temporaryROMs: temporaryROMs,
            wiredResources: wired,
            restoreResources: restores,
            failures: failures
        )
    }

    /// Removes any `[[shared_resource]]` entries in `<gameDir>/mods/preloaded/state.toml` whose path
    /// points into `temporaryRoot` (left behind by a crash or forced quit).
    public static func cleanupDanglingDonorResources(in gameDir: URL, temporaryRoot: URL) {
        let stateURL = ModState.file(in: gameDir)
        let current = ModState.sharedResources(in: stateURL)
        var removals: [String: String?] = [:]
        for (key, path) in current where isPath(path, inside: temporaryRoot) {
            removals[key] = Optional<String>.none
        }
        if !removals.isEmpty {
            try? ModState.setSharedResources(removals, in: stateURL)
        }
    }

    /// Scans all profiles under `profilesRoot` and clears any dangling `temporaryRoot` donor paths in `state.toml`.
    public static func removeLeftoverDonorState(in profilesRoot: URL, temporaryRoot: URL) {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: profilesRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        for profileDir in children {
            let isDir = (try? profileDir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDir else { continue }
            cleanupDanglingDonorResources(in: gameDirectory(in: profileDir), temporaryRoot: temporaryRoot)
        }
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
        case .cue, .bin, .chd:
            // A disc is prepared by `DiscCheck.playable`.
            throw .changed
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
                case .file, .cue, .bin, .chd: Data()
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
            case .file, .cue, .bin, .chd: []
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
