import ArchiveKit
import Foundation
import LauncherKit
import Testing
@testable import MMXLauncherPlusKit

@Suite("ProfileBuilder, SaveBackup, GameLaunch, and GameReport")
struct ProfileBuilderTests {
    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "mmx-\(name)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeBuiltGame(
        in root: URL,
        version: String = "2026.12.12.1",
        execBody: String = "exec-v1",
        configBody: String? = "[General]\nSkipLauncher = 0\n",
        stateBody: String? = "default_state = true\n",
        packageMarker: String = "pkg-v1",
        assetMarker: String = "asset-v1",
        cacheMarker: String = "cache-v1"
    ) throws -> GameBuilder.BuiltGame {
        let fm = FileManager.default
        let staged = root.appending(path: "staged-\(version)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)

        let exec = staged.appending(path: Game.x1.executableName)
        try Data("#!/bin/sh\n# \(execBody)\n".utf8).write(to: exec)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exec.path)

        let mods = staged.appending(path: "mods/preloaded", directoryHint: .isDirectory)
        try fm.createDirectory(at: mods.appending(path: "packages/zero", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try Data(packageMarker.utf8).write(to: mods.appending(path: "packages/zero/manifest.toml"))
        if let stateBody {
            try Data(stateBody.utf8).write(to: mods.appending(path: "state.toml"))
        }

        let assets = staged.appending(path: "assets", directoryHint: .isDirectory)
        try fm.createDirectory(at: assets, withIntermediateDirectories: true)
        try Data(assetMarker.utf8).write(to: assets.appending(path: "boxart.tga"))

        let cache = staged.appending(path: "cache/mmx-source", directoryHint: .isDirectory)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data(cacheMarker.utf8).write(to: cache.appending(path: "saber-v1.bin"))

        var configURL: URL?
        if let configBody {
            let cfg = staged.appending(path: "config.ini")
            try Data(configBody.utf8).write(to: cfg)
            configURL = cfg
        }

        let recipe = BuildRecipe(
            version: version,
            release: version,
            game: .x1,
            repoURL: BuildRecipe.x1.repoURL,
            commit: BuildRecipe.x1.commit,
            snesrecompCommit: BuildRecipe.x1.snesrecompCommit,
            recompUICommit: BuildRecipe.x1.recompUICommit
        )
        return GameBuilder.BuiltGame(
            recipe: recipe,
            root: staged,
            executable: exec,
            modsPreloaded: mods,
            configINI: configURL,
            assets: assets,
            mmxSourceCache: cache
        )
    }

    @Test("ProfileBuilder.install stages executable, mods, assets, cache, config, saves, and info")
    func installProfile() throws {
        let fm = FileManager.default
        let temp = try makeTempDir("install")
        defer { try? fm.removeItem(at: temp) }

        let built = try makeBuiltGame(in: temp)
        let profileDir = temp.appending(path: "Profiles/\(UUID().uuidString)", directoryHint: .isDirectory)
        let info = ProfileBuilder.Info(game: .x1, version: "2026.12.12.1", romSHA256: Game.x1.expectedSHA256)

        let gameDir = try ProfileBuilder.install(built: built, into: profileDir, info: info)

        #expect(fm.isExecutableFile(atPath: gameDir.appending(path: Game.x1.executableName).path))
        #expect(fm.fileExists(atPath: gameDir.appending(path: "mods/preloaded/packages/zero/manifest.toml").path))
        #expect(fm.fileExists(atPath: gameDir.appending(path: "assets/boxart.tga").path))
        #expect(fm.fileExists(atPath: gameDir.appending(path: "cache/mmx-source/saber-v1.bin").path))
        #expect(fm.fileExists(atPath: gameDir.appending(path: "config.ini").path))
        #expect(fm.fileExists(atPath: gameDir.appending(path: "saves").path))

        let readInfo = ProfileBuilder.Info.read(from: profileDir)
        #expect(readInfo?.version == "2026.12.12.1")
        #expect(readInfo?.romSHA256 == Game.x1.expectedSHA256)

        let integrity = ProfileBuilder.integrity(of: profileDir, game: .x1)
        #expect(integrity.isPlayable)
        #expect(integrity.missing.isEmpty)
        #expect(ProfileBuilder.profileSize(at: profileDir) > 0)
    }

    @Test("ProfileBuilder.update strictly preserves config.ini, mmx-password.srm, saves/, and mods/preloaded/state.toml")
    func updatePreservesPlayerState() throws {
        let fm = FileManager.default
        let temp = try makeTempDir("update")
        defer { try? fm.removeItem(at: temp) }

        let builtV1 = try makeBuiltGame(in: temp, version: "2026.12.12.1", execBody: "exec-v1")
        let profileDir = temp.appending(path: "Profiles/\(UUID().uuidString)", directoryHint: .isDirectory)
        let gameDir = try ProfileBuilder.install(built: builtV1, into: profileDir)

        // Player customizes config.ini, password saves, save states, and mod state.
        let playerConfig = "[General]\nSkipLauncher = 1\n[Graphics]\nWidescreen = 1\n"
        let playerSRM = Data("PASSWORD_SRAM_DATA".utf8)
        let playerSRMBak = Data("PASSWORD_SRAM_BACKUP".utf8)
        let playerSlot = Data("SAVESTATE_SLOT_0".utf8)
        let playerModState = "enabled_mods = [\"zero\"]\n"

        try Data(playerConfig.utf8).write(to: gameDir.appending(path: "config.ini"))
        try playerSRM.write(to: gameDir.appending(path: "mmx-password.srm"))
        try playerSRMBak.write(to: gameDir.appending(path: "mmx-password.srm.bak"))
        try playerSlot.write(to: gameDir.appending(path: "saves/slot0.state"))
        try Data(playerModState.utf8).write(to: gameDir.appending(path: "mods/preloaded/state.toml"))

        // New build ships updated executable/assets/mods/cache and different default config & state.toml.
        let builtV2 = try makeBuiltGame(
            in: temp,
            version: "2026.12.15.1",
            execBody: "exec-v2",
            configBody: "[General]\nSkipLauncher = 0\n",
            stateBody: "default_state = overwritten\n",
            packageMarker: "pkg-v2",
            assetMarker: "asset-v2",
            cacheMarker: "cache-v2"
        )

        _ = try ProfileBuilder.update(built: builtV2, in: profileDir)

        // Built artifacts are updated.
        let execText = try String(contentsOf: gameDir.appending(path: Game.x1.executableName), encoding: .utf8)
        #expect(execText.contains("exec-v2"))
        #expect(try String(contentsOf: gameDir.appending(path: "mods/preloaded/packages/zero/manifest.toml"), encoding: .utf8) == "pkg-v2")
        #expect(try String(contentsOf: gameDir.appending(path: "assets/boxart.tga"), encoding: .utf8) == "asset-v2")
        #expect(try String(contentsOf: gameDir.appending(path: "cache/mmx-source/saber-v1.bin"), encoding: .utf8) == "cache-v2")

        // Player files are strictly preserved.
        #expect(try String(contentsOf: gameDir.appending(path: "config.ini"), encoding: .utf8) == playerConfig)
        #expect(try Data(contentsOf: gameDir.appending(path: "mmx-password.srm")) == playerSRM)
        #expect(try Data(contentsOf: gameDir.appending(path: "mmx-password.srm.bak")) == playerSRMBak)
        #expect(try Data(contentsOf: gameDir.appending(path: "saves/slot0.state")) == playerSlot)
        #expect(try String(contentsOf: gameDir.appending(path: "mods/preloaded/state.toml"), encoding: .utf8) == playerModState)
        #expect(ProfileBuilder.Info.read(from: profileDir)?.version == "2026.12.15.1")

        // If config.ini was missing, update copies the default config.ini.
        try fm.removeItem(at: gameDir.appending(path: "config.ini"))
        _ = try ProfileBuilder.update(built: builtV2, in: profileDir)
        #expect(try String(contentsOf: gameDir.appending(path: "config.ini"), encoding: .utf8) == "[General]\nSkipLauncher = 0\n")
    }

    @Test("SaveBackup creates, restores, and prunes dated zip backups for mmx-password.srm and saves/")
    func saveBackupCreateRestorePrune() async throws {
        let fm = FileManager.default
        let temp = try makeTempDir("backups")
        defer { try? fm.removeItem(at: temp) }

        let gameDir = temp.appending(path: "game", directoryHint: .isDirectory)
        let savesDir = SaveLayout.mmx.saves(game: gameDir)
        let backupsDir = temp.appending(path: "Backups", directoryHint: .isDirectory)
        try fm.createDirectory(at: savesDir, withIntermediateDirectories: true)

        let srmInitial = Data("PASS_V1".utf8)
        let srmBakInitial = Data("PASS_BAK_V1".utf8)
        let slotInitial = Data("STATE_V1".utf8)
        try srmInitial.write(to: gameDir.appending(path: "mmx-password.srm"))
        try srmBakInitial.write(to: gameDir.appending(path: "mmx-password.srm.bak"))
        try slotInitial.write(to: savesDir.appending(path: "slot1.state"))
        // Place a decoy ROM inside gameDir to ensure backups never include ROMs.
        try Data("ROMBYTES".utf8).write(to: gameDir.appending(path: "mmx.sfc"))

        let t1 = Date(timeIntervalSince1970: 1_795_000_000)
        let t2 = Date(timeIntervalSince1970: 1_795_000_120)
        let t3 = Date(timeIntervalSince1970: 1_795_000_240)

        let zip1 = try await ProfileBuilder.backupSaves(gameFolder: gameDir, into: backupsDir, profileName: "Mega Man X", date: t1)
        let zipEntries = try Zip.names(zip1)
        #expect(zipEntries.contains("mmx-password.srm"))
        #expect(zipEntries.contains("mmx-password.srm.bak"))
        #expect(zipEntries.contains("slot1.state"))
        #expect(!zipEntries.contains("mmx.sfc"))

        // Mutate saves, create two more backups, then restore zip1.
        try Data("PASS_V2".utf8).write(to: gameDir.appending(path: "mmx-password.srm"))
        try Data("STATE_V2".utf8).write(to: savesDir.appending(path: "slot1.state"))

        _ = try await ProfileBuilder.backupSaves(gameFolder: gameDir, into: backupsDir, profileName: "Mega Man X", date: t2)
        _ = try await ProfileBuilder.backupSaves(gameFolder: gameDir, into: backupsDir, profileName: "Mega Man X", date: t3)
        #expect(ProfileBuilder.listBackups(in: backupsDir).count == 3)

        try await ProfileBuilder.restoreSaves(zip1, intoGame: gameDir)
        #expect(try Data(contentsOf: gameDir.appending(path: "mmx-password.srm")) == srmInitial)
        #expect(try Data(contentsOf: gameDir.appending(path: "mmx-password.srm.bak")) == srmBakInitial)
        #expect(try Data(contentsOf: savesDir.appending(path: "slot1.state")) == slotInitial)

        // Prune to keep 2 newest backups.
        let removed = try ProfileBuilder.pruneBackups(in: backupsDir, keep: 2)
        #expect(removed.count == 1)
        #expect(ProfileBuilder.listBackups(in: backupsDir).count == 2)
    }

    @Test("ProfileBuilder.duplicate and delete with keepSaves preserve saves via SaveLayout.mmx")
    func duplicateAndDeleteKeepSaves() async throws {
        let fm = FileManager.default
        let temp = try makeTempDir("dup-del")
        defer { try? fm.removeItem(at: temp) }

        let built = try makeBuiltGame(in: temp)
        let profilesRoot = temp.appending(path: "Profiles", directoryHint: .isDirectory)
        let keptRoot = temp.appending(path: "Kept Saves", directoryHint: .isDirectory)
        let originalDir = profilesRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let copyDir = profilesRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)

        let gameDir = try ProfileBuilder.install(built: built, into: originalDir)
        try Data("PASS".utf8).write(to: gameDir.appending(path: "mmx-password.srm"))
        try Data("SLOT".utf8).write(to: gameDir.appending(path: "saves/slot0.state"))

        try ProfileBuilder.duplicate(from: originalDir, to: copyDir)
        #expect(fm.fileExists(atPath: copyDir.appending(path: "game/mmx-password.srm").path))
        #expect(fm.fileExists(atPath: copyDir.appending(path: "game/saves/slot0.state").path))

        let kept = try await ProfileBuilder.delete(
            profileDir: originalDir,
            keepSaves: true,
            keptSavesRoot: keptRoot,
            profileName: "Mega Man X"
        )
        #expect(!fm.fileExists(atPath: originalDir.path))
        let keptFolder = try #require(kept)
        #expect(fm.fileExists(atPath: keptFolder.appending(path: "saves/slot0.state").path))
        #expect(fm.fileExists(atPath: keptFolder.appending(path: "mmx-password.srm").path))
        #expect(!ProfileBuilder.listBackups(in: keptFolder.appending(path: "Backups")).isEmpty)
    }

    @Test("GameLaunch prepares plain ROMs in place and unpacks/cleans TemporaryROM and rom.cfg")
    func gameLaunchPreparation() async throws {
        let fm = FileManager.default
        let temp = try makeTempDir("launch")
        defer { try? fm.removeItem(at: temp) }

        let romData = Data("MEGAMAN_X_ROM_BYTES".utf8)
        let sha = ROMCheck.sha256(of: romData)
        let plainURL = temp.appending(path: "mmx.sfc")
        try romData.write(to: plainURL)

        let runROMRoot = temp.appending(path: "RunROM", directoryHint: .isDirectory)
        let inPlace = try await GameLaunch.prepareROM(
            GameLaunch.ROM(url: plainURL, game: .x1, kind: .file, sha256: sha),
            root: runROMRoot
        )
        #expect(inPlace.url == plainURL)
        #expect(inPlace.folder == nil)

        let zipURL = temp.appending(path: "mmx.zip")
        _ = try await Zip.pack(files: [plainURL], to: zipURL)
        let unpacked = try await GameLaunch.prepareROM(
            GameLaunch.ROM(url: zipURL, game: .x1, kind: .zip, member: "mmx.sfc", sha256: sha),
            root: runROMRoot
        )
        let folder = try #require(unpacked.folder)
        let perms = (try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o700)
        #expect(fm.fileExists(atPath: unpacked.url.path))
        unpacked.discard()
        #expect(!fm.fileExists(atPath: folder.path))

        // rom.cfg write & cleanup
        let gameDir = temp.appending(path: "game", directoryHint: .isDirectory)
        try GameLaunch.writeRomConfig(rom: plainURL, in: gameDir)
        let cfg = gameDir.appending(path: GameLaunch.romConfigFilename)
        #expect(fm.fileExists(atPath: cfg.path))
        GameLaunch.removeRomConfig(in: gameDir)
        #expect(!fm.fileExists(atPath: cfg.path))
    }

    @Test("GameReport collects logs, config.ini, last_run_report.json, and crash files while excluding ROMs")
    func gameReportExcludesROMs() async throws {
        let fm = FileManager.default
        let temp = try makeTempDir("report")
        defer { try? fm.removeItem(at: temp) }

        let gameDir = temp.appending(path: "game", directoryHint: .isDirectory)
        let logsDir = gameDir.appending(path: "logs", directoryHint: .isDirectory)
        try fm.createDirectory(at: logsDir, withIntermediateDirectories: true)

        let sessionLog = temp.appending(path: "session.log")
        try Data("[host +0.01s] started\n".utf8).write(to: sessionLog)
        try Data("runtime log".utf8).write(to: logsDir.appending(path: "mmx-123-run.log"))
        try Data("{\"exit\":134}".utf8).write(to: gameDir.appending(path: "last_run_report.json"))
        try Data("[General]\nSkipLauncher = 1\n".utf8).write(to: gameDir.appending(path: "config.ini"))
        try Data("{\"signal\":6}".utf8).write(to: gameDir.appending(path: "crash_report_1.json"))

        // ROMs and archives that must never appear in a report.
        try Data("ROM".utf8).write(to: gameDir.appending(path: "mmx.sfc"))
        try Data("ROM".utf8).write(to: gameDir.appending(path: "mmx.smc"))
        try Data("ZIP".utf8).write(to: logsDir.appending(path: "mmx.zip"))
        try Data("C".utf8).write(to: gameDir.appending(path: "generated.c"))

        let collected = GameReport.files(game: gameDir, sessionLog: sessionLog, pid: 123)
        let collectedNames = Set(collected.map(\.lastPathComponent))
        #expect(collectedNames == ["session.log", "mmx-123-run.log", "last_run_report.json", "config.ini", "crash_report_1.json"])

        let outDir = temp.appending(path: "Reports", directoryHint: .isDirectory)
        try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
        let zip = try await GameReport.report.makeZip(files: collected, about: "Test report", in: outDir, game: Game.x1.executableName)
        let zippedNames = Set(try Zip.names(zip))
        #expect(zippedNames == ["about.txt", "session.log", "mmx-123-run.log", "last_run_report.json", "config.ini", "crash_report_1.json"])
    }
}
