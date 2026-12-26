import AppKit
import AppTestKit
import ArchiveKit
import ControllerKit
import Foundation
import LauncherKit
import LogKit
import MMXLauncherPlusKit
import ProcessKit
import SwiftData

extension SelfTest {
    static func runIfRequested(model: AppModel) {
        run {
            // Store location & /tmp guard
            check("Store.isOverridden is true", Store.isOverridden)
            check("the database file is in /tmp",
                  FileManager.default.fileExists(atPath: Store.url.path) && Store.url.path.hasPrefix("/tmp/"),
                  Store.url.path)
            let beforeProfiles = (try? model.context.fetchCount(FetchDescriptor<Profile>())) ?? -1
            check("the database opens empty", beforeProfiles == 0, "\(beforeProfiles) profiles")

            // Refusal checks via TestRun
            let refusedNoStore: Bool = {
                do {
                    _ = try TestRun.storeURL(env: [:], arguments: ["--selftest"])
                    return false
                } catch TestRun.Refusal.noTestStore {
                    return true
                } catch {
                    return false
                }
            }()
            check("TestRun refuses --selftest without APP_STORE", refusedNoStore)

            let refusedOutsideTmp: Bool = {
                do {
                    _ = try TestRun.storeURL(env: ["APP_STORE": "/Users/nobody/bad.store"], arguments: [])
                    return false
                } catch TestRun.Refusal.outsideTemporaryFolder("/Users/nobody/bad.store") {
                    return true
                } catch {
                    return false
                }
            }()
            check("TestRun refuses APP_STORE outside /tmp", refusedOutsideTmp)

            // SwiftData round-trip (Profile + RomSource)
            let profile = Profile(name: "Self-test X1", gameVersion: "0.1.0", game: .x1)
            let romURL = URL(fileURLWithPath: "/tmp/mmx.sfc")
            let rom = RomSource(game: .x1, url: romURL, kind: .file, sha256: Game.x1.expectedSHA256)
            model.context.insert(profile)
            model.context.insert(rom)
            try? model.context.save()
            check("a profile is saved and read back",
                  (try? model.context.fetch(FetchDescriptor<Profile>()))?.map(\.name) == ["Self-test X1"])
            check("a RomSource is saved and read back",
                  model.rom(for: .x1)?.sha256 == Game.x1.expectedSHA256)
            try? model.context.delete(model: Profile.self)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()

            // Log store write check
            let marker = "Self-test log marker \(UUID().uuidString)"
            model.log.post(.info, marker, source: "SelfTest")
            try? await Task.sleep(for: .milliseconds(200))
            check("the log receives a written line",
                  model.log.entries.contains { $0.source == "SelfTest" && $0.message == marker })

            // Kit metadata & SaveLayout.mmx
            check("Game.allCases lists X1 to X6", Game.allCases == [.x1, .x2, .x3, .x4, .x5, .x6])
            check("all six games are playable",
                  Game.allCases.allSatisfy(\.isPlayableInCurrentMilestone))
            check("donor shared resource keys match",
                  Game.x1.sharedResourceKey == nil && Game.x2.sharedResourceKey == "megaman-x.source.x2" && Game.x3.sharedResourceKey == "megaman-x.source.x3")
            check("SaveLayout.mmx keeps config.ini and mmx-password.srm",
                  SaveLayout.mmx.settings.contains("config.ini") && SaveLayout.mmx.settings.contains("mmx-password.srm"))

            // About credits
            let about = AboutCredits.make(versions: [.x1: "0.1.0"])
            var links = Set<URL>()
            about.enumerateAttribute(.link, in: NSRange(location: 0, length: about.length)) { value, _, _ in
                if let url = value as? URL { links.insert(url) }
            }
            check("About links to upstream projects, PolyForm license and the controller icons",
                  links == Set([Credits.megaManXRecomp, Credits.snesrecomp, Credits.psxrecomp, Credits.libchdr, Credits.upstreamLicenseURL, Credits.upstreamPermissionsURL, ControllerIcons.creditURL]),
                  "\(links)")
            check("About credits mention mstan, RetroPortingToolKit, RaphaelAzev, and Project Zero",
                  about.string.contains(Credits.recompAuthor)
                      && about.string.contains(Credits.engineGroup)
                      && about.string.contains(Credits.saberZeroAuthor)
                      && about.string.contains(Credits.projectZeroName),
                  about.string)

            await checkROMVerificationAndCrossGameSlots(model: model)
            checkBuildTools()
            checkBuildRecipeAndLinks()
            checkGameSettingsRoundTrip()
            await checkProfilesLaunchReportAndBackups(model: model)
            await checkDonorROMWiringAndCleanup(model: model)
            await checkRecipeUpdateAndRebuildBanner(model: model)
            await checkLiveX1Build(model: model)
            await checkDiscGames(model: model)
            await checkSidebar(model: model)
        }
    }

    private static func checkGameSettingsRoundTrip() {
        let fm = FileManager.default
        let tempDir = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-settings-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let configURL = GameSettings.file(in: tempDir)
        let seeded = """
        # Keep this header comment
        [General]
        SkipLauncher = 0
        UnknownGeneral = preserved

        [Graphics]
        ; Graphics comment
        WindowScale = 3
        OutputMethod = OpenGL
        DisplayAspect = 16:9
        Widescreen = 1

        [CustomExtra]
        Flag = yes
        """
        try? seeded.write(to: configURL, atomically: true, encoding: .utf8)

        var settings = GameSettings.load(from: configURL)
        settings.skipLauncher = true
        settings.windowScale = 4
        settings.linearFiltering = true
        settings.noSpriteLimits = true
        settings.audioFreq = .snes32040
        settings.audioChannels = .mono
        settings.audioSamples = .s1024
        settings.keyMap[.openLauncher] = "Ctrl+Shift+L"
        settings.enableGamepad2 = false
        settings.gamepadDeadzone = 7500
        settings.controlsP1[.b] = "X"
        settings.controlsP2[.a] = "R2"
        do {
            try settings.save(to: configURL)
        } catch {
            check("GameSettings saves config.ini in /tmp", false, "\(error)")
            return
        }

        let text = (try? String(contentsOf: configURL, encoding: .utf8)) ?? ""
        let reloaded = GameSettings.load(from: configURL)
        check("GameSettings round-trip preserves comments, unknown keys, and updates all sections",
              reloaded == settings
                  && text.contains("# Keep this header comment")
                  && text.contains("; Graphics comment")
                  && text.contains("UnknownGeneral = preserved")
                  && text.contains("[CustomExtra]")
                  && text.contains("Flag = yes")
                  && reloaded.skipLauncher
                  && reloaded.audioFreq == .snes32040
                  && reloaded.controlsP1[.b] == "X"
                  && reloaded.controlsP2[.a] == "R2",
              text)
    }

    private static func checkBuildRecipeAndLinks() {
        let x1 = BuildRecipe.current(for: .x1)
        let x2 = BuildRecipe.current(for: .x2)
        let x3 = BuildRecipe.current(for: .x3)
        check("BuildRecipe.current(for: .x1) pins MegaManXSNESRecomp fe7dc88e",
              x1?.commit.hasPrefix("fe7dc88e") == true
                  && x1?.engineCommit?.hasPrefix("60d8b0d8") == true
                  && x1?.recompUICommit?.hasPrefix("78206efd") == true)
        check("BuildRecipe.current(for: .x2) pins MegaManX2Recomp 2f284a39",
              x2?.commit.hasPrefix("2f284a39") == true
                  && x2?.engineCommit?.hasPrefix("72cecbd6") == true
                  && x2?.executable == "MegaManX2SNESRecomp")
        check("BuildRecipe.current(for: .x3) pins MegamanX3SNESRecomp fbe4ea82",
              x3?.commit.hasPrefix("fbe4ea82") == true
                  && x3?.engineCommit?.hasPrefix("635c5581") == true
                  && x3?.executable == "MegaManX3SNESRecomp")
    }

    private static func checkLiveX1Build(model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        guard let romPath = env["MMX_X1_ROM_PATH"], !romPath.isEmpty else {
            skip("live Mega Man X build: set MMX_X1_ROM_PATH and APP_SELFTEST_BUILD=1")
            return
        }

        let verified: ROMCheck.VerifiedROM
        do {
            verified = try await ROMCheck.verify(url: URL(fileURLWithPath: romPath), expectedGame: .x1)
            check("MMX_X1_ROM_PATH verifies as Mega Man X (USA) (Rev 1)", verified.game == .x1)
        } catch {
            check("MMX_X1_ROM_PATH verifies as Mega Man X (USA) (Rev 1)", false, "\(error)")
            return
        }

        guard env["APP_SELFTEST_BUILD"] == "1" else {
            skip("live Mega Man X build: set APP_SELFTEST_BUILD=1")
            return
        }

        let fm = FileManager.default
        let buildRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-build-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: buildRoot) }

        do {
            try fm.createDirectory(at: buildRoot, withIntermediateDirectories: true)
            let toolsRoot = buildRoot.appending(path: "Tools", directoryHint: .isDirectory)
            let startedAt = ContinuousClock.now
            let tools = try await BuildTools.prepare(in: toolsRoot) { line in
                print("[SelfTest/Tools] \(line)")
            }
            let builder = GameBuilder(recipe: .x1, buildRoot: buildRoot, tools: tools)
            let built = try await builder.build(
                rom: GameBuilder.ROMInput(url: verified.url, kind: verified.kind, member: verified.member),
                progress: GameBuilder.Progress(
                    step: { step in print("[SelfTest/Step] \(step)") },
                    compiled: { done, total in
                        if done == total || done % 50 == 0 {
                            print("[SelfTest/Compile] \(done)/\(total)")
                        }
                    },
                    line: { _ in }
                )
            )
            let elapsed = ContinuousClock.now - startedAt

            let execExists = fm.isExecutableFile(atPath: built.executable.path)
            check("MegaManXSNESRecomp executable was built",
                  execExists && built.executable.lastPathComponent == "MegaManXSNESRecomp",
                  built.executable.path)

            var archOK = false
            do {
                try GameBuilder.checkArchitecture(binary: built.executable)
                archOK = true
            } catch {
                archOK = false
            }
            check("MegaManXSNESRecomp targets arm64", archOK)

            let otool = try? Shell.runSync("/usr/bin/otool", ["-L", built.executable.path], options: Shell.Options(timeout: .seconds(20)))
            let otoolText = otool?.text ?? ""
            var linksOK = false
            do {
                try GameBuilder.checkLinks(binary: built.executable)
                linksOK = true
            } catch {
                linksOK = false
            }
            check("MegaManXSNESRecomp has zero /opt/homebrew or /usr/local links", linksOK, otoolText)

            let workLeftovers = (try? fm.contentsOfDirectory(atPath: buildRoot.appending(path: "Work").path)) ?? []
            let romLeftovers = (try? fm.contentsOfDirectory(atPath: builder.temporaryROMRoot.path)) ?? []
            check("build cleans up Work/ and RunROM/ after completion",
                  workLeftovers.isEmpty && romLeftovers.isEmpty,
                  "Work=\(workLeftovers.count) RunROM=\(romLeftovers.count)")

            await checkModsAcceptDonorROMs(model: model, built: built, x1: verified, env: env)

            print("[SelfTest/LiveBuild] completed in \(elapsed)\n\(otoolText.trimmingCharacters(in: .whitespacesAndNewlines))")
        } catch {
            check("live Mega Man X build succeeded", false, "\(error)")
        }
    }

    /// The real game with the mods that need X2 and X3 turned on: only the game can say it found the ROMs.
    private static func checkModsAcceptDonorROMs(model: AppModel, built: GameBuilder.BuiltGame, x1: ROMCheck.VerifiedROM, env: [String: String]) async {
        guard let x2Path = env["MMX_X2_ROM_PATH"], let x3Path = env["MMX_X3_ROM_PATH"] else {
            skip("X1 mods with the real X2 and X3 ROMs: set MMX_X2_ROM_PATH and MMX_X3_ROM_PATH")
            return
        }
        let profile = Profile(name: "Donor Mods", gameVersion: BuildRecipe.x1.version, game: .x1)
        defer {
            try? FileManager.default.removeItem(at: profile.folder)
            try? model.context.delete(model: Profile.self)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()
            model.lastGameFailure = nil
            model.playFailure = nil
            model.selection = nil
        }
        do throws(any Error) {
            let x2 = try await ROMCheck.verify(url: URL(fileURLWithPath: x2Path), expectedGame: .x2)
            let x3 = try await ROMCheck.verify(url: URL(fileURLWithPath: x3Path), expectedGame: .x3)
            for rom in [x1, x2, x3] {
                model.context.insert(RomSource(game: rom.game, url: rom.url, kind: RomSourceKind(rom.kind), member: rom.member, sha256: rom.sha256))
            }
            _ = try ProfileBuilder.install(built: built, into: profile.folder)
            model.context.insert(profile)
            try model.context.save()
            model.selection = profile.uuid

            let stateURL = ModState.file(in: profile.gameFolder)
            let catalog = ModCatalog.builtIn(for: .x1)
            var selections: [ModCatalog.FeatureKey: ModCatalog.FeatureState] = [:]
            for feature in catalog where ["megaman-x.armor", "megaman-x.weapons.x2", "megaman-x.weapons.x3"].contains(feature.packageID) {
                ModCatalog.toggling(feature, enabled: true, in: catalog, selections: &selections)
            }
            let existing = (try? String(contentsOf: stateURL, encoding: .utf8)) ?? ""
            try Data(ModCatalog.updatingState(selections, catalog: catalog, in: existing).utf8).write(to: stateURL)
        } catch {
            check("a profile with the X2 and X3 mods is ready", false, "\(error)")
            return
        }

        await model.play()
        try? await Task.sleep(for: .seconds(12))
        let stillRunning = model.isPlaying
        let playFailure = model.playFailure
        model.stopGame()
        for _ in 0..<100 where model.isPlaying { try? await Task.sleep(for: .milliseconds(50)) }

        let logs = profile.gameFolder.appending(path: "logs", directoryHint: .isDirectory)
        let text = ((try? FileManager.default.contentsOfDirectory(at: logs, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "log" }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined()
        let refusals = text.split(separator: "\n").filter { $0.contains("failed") || $0.contains("Select your") }
        let extracted = (try? FileManager.default.contentsOfDirectory(atPath: profile.gameFolder.appending(path: "cache/mmx-source").path)) ?? []
        check("the game takes the X2 and X3 ROMs for X armor and weapons",
              stillRunning && text.contains("first frame simulated") && refusals.isEmpty
                  && extracted.contains { $0.hasPrefix("x2-armor") },
              "running=\(stillRunning) playFailure=\(String(describing: playFailure)) refusals=\(refusals) extracted=\(extracted) log=\(text.prefix(3000))")
        print("[SelfTest/DonorMods] \(extracted.sorted())")
    }

    /// The player's own X4, X5 and X6 discs through the whole app: choose, build, play, stop. Needs the real discs and about
    /// two minutes a game, so it only runs when asked.
    private static func checkDiscGames(model: AppModel) async {
        let env = ProcessInfo.processInfo.environment
        for (game, variable) in [(Game.x4, "MMX_X4_DISC_PATH"), (.x5, "MMX_X5_DISC_PATH"), (.x6, "MMX_X6_DISC_PATH")] {
            guard env["APP_SELFTEST_BUILD"] == "1", let path = env[variable] else {
                skip("live \(game.displayName) build: set APP_SELFTEST_BUILD=1 and \(variable)")
                continue
            }
            let clock = ContinuousClock()
            let checking = clock.now
            await model.choose(URL(fileURLWithPath: path), on: game)
            let checked = clock.now - checking
            if case .failed(let problem, _) = model.welcomeState(for: game) {
                check("\(game.displayName): the disc is accepted", false, problem.message)
                continue
            }
            let building = clock.now
            model.startInstall(for: game)
            while model.installTask != nil { try? await Task.sleep(for: .milliseconds(200)) }
            let built = clock.now - building
            guard let profile = model.newestProfile(of: game) else {
                check("\(game.displayName): builds from the disc", false, model.install?.failure ?? "no profile")
                model.install = nil
                continue
            }
            check("\(game.displayName): builds from the disc", true)
            let leftovers = ["build", "mm\(game.rawValue)/\(game.bootFile ?? "")"].filter {
                FileManager.default.fileExists(atPath: DataFolder.buildRoot.appending(path: "Sources/\(BuildRecipe.current(for: game)!.folderName)/\($0)").path)
            }
            check("\(game.displayName): nothing made from the disc is left in the build folder", leftovers.isEmpty, "\(leftovers)")

            model.activeGame = game
            model.selection = profile.uuid
            await model.play()
            let log = model.game?.log
            func text() -> String { log.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "" }
            for _ in 0..<60 where model.isPlaying && !text().contains("end=game_entry") { try? await Task.sleep(for: .milliseconds(500)) }
            try? await Task.sleep(for: .seconds(5))
            check("\(game.displayName): the game starts from the disc and keeps running",
                  model.isPlaying && text().contains("end=game_entry"), "\(String(describing: model.playFailure)) \(text().suffix(2000))")
            model.stopGame()
            for _ in 0..<200 where model.isPlaying { try? await Task.sleep(for: .milliseconds(50)) }
            check("\(game.displayName): Stop ends it, with its memory card in the profile",
                  !model.isPlaying && FileManager.default.fileExists(atPath: profile.savesFolder.appending(path: "card1.mcd").path))
            print("[SelfTest/Disc] \(game.displayName): checked in \(checked), built in \(built)")
        }
        try? model.context.delete(model: Profile.self)
        try? model.context.delete(model: RomSource.self)
        try? model.context.save()
        model.selection = nil
        model.lastGameFailure = nil
        model.playFailure = nil
        model.activeGame = .x1
        model.sidebar = .x1
    }

    private static func checkBuildTools() {
        let fm = FileManager.default
        let toolsRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-tools-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: toolsRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: toolsRoot) }

        let status = BuildTools.checkStatus(in: toolsRoot)
        check("BuildTools.checkStatus reports missing isolated tools in clean /tmp folder",
              !status.hasCMake && !status.hasNinja && !status.hasPython && !status.isReady)

        let cmakeArgs = BuildTools.cmakeBaseArguments()
        check("BuildTools.cmakeBaseArguments isolates prefix paths and sets arm64",
              cmakeArgs.contains("-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local")
                  && cmakeArgs.contains("-DCMAKE_OSX_ARCHITECTURES=arm64"))
    }

    private static func checkProfilesLaunchReportAndBackups(model: AppModel) async {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-profiles-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: tempRoot)
            try? model.context.delete(model: Profile.self)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()
            model.profileMessage = nil
            model.backupMessage = nil
            model.backupError = nil
            model.lastGameFailure = nil
            model.playFailure = nil
            model.selection = nil
        }

        // Prepare a fake built game in /tmp.
        func makeFakeBuild(version: String, marker: String, exitCode: Int32) -> GameBuilder.BuiltGame {
            let staged = tempRoot.appending(path: "build-\(version)-\(UUID().uuidString)", directoryHint: .isDirectory)
            let mods = staged.appending(path: "mods/preloaded", directoryHint: .isDirectory)
            let assets = staged.appending(path: "assets", directoryHint: .isDirectory)
            let cache = staged.appending(path: "cache/mmx-source", directoryHint: .isDirectory)
            try? fm.createDirectory(at: mods.appending(path: "packages/zero", directoryHint: .isDirectory), withIntermediateDirectories: true)
            try? fm.createDirectory(at: assets, withIntermediateDirectories: true)
            try? fm.createDirectory(at: cache, withIntermediateDirectories: true)

            let exec = staged.appending(path: Game.x1.executableName)
            let script = """
            #!/bin/sh
            echo "[host +0.010s] \(marker)"
            exit \(exitCode)
            """
            try? Data(script.utf8).write(to: exec)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exec.path)
            try? Data("pkg=\(marker)".utf8).write(to: mods.appending(path: "packages/zero/manifest.toml"))
            try? Data("default_state = true\n".utf8).write(to: mods.appending(path: "state.toml"))
            try? Data("asset=\(marker)".utf8).write(to: assets.appending(path: "boxart.tga"))
            try? Data("cache=\(marker)".utf8).write(to: cache.appending(path: "saber-v1.bin"))
            let cfg = staged.appending(path: "config.ini")
            try? Data("[General]\nSkipLauncher = 0\n".utf8).write(to: cfg)

            let recipe = BuildRecipe(
                version: version,
                release: version,
                game: .x1,
                repoURL: BuildRecipe.x1.repoURL,
                commit: BuildRecipe.x1.commit,
                engineCommit: BuildRecipe.x1.engineCommit,
                recompUICommit: BuildRecipe.x1.recompUICommit
            )
            return GameBuilder.BuiltGame(
                recipe: recipe,
                root: staged,
                executable: exec,
                modsPreloaded: mods,
                configINI: cfg,
                assets: assets,
                mmxSourceCache: cache
            )
        }

        // 1. Install profile into /tmp DataFolder
        let v1Build = makeFakeBuild(version: "2026.12.12.1", marker: "v1-ok", exitCode: 0)
        let profile = Profile(name: "Mega Man X", gameVersion: "2026.12.12.1", game: .x1)
        let installedGameDir = try? ProfileBuilder.install(
            built: v1Build,
            into: profile.folder,
            info: ProfileBuilder.Info(game: .x1, version: "2026.12.12.1", romSHA256: Game.x1.expectedSHA256)
        )
        model.context.insert(profile)
        try? model.context.save()
        model.selection = profile.uuid
        check("ProfileBuilder.install populates game folder and profile.json",
              installedGameDir != nil
                  && fm.isExecutableFile(atPath: profile.executable.path)
                  && fm.fileExists(atPath: profile.gameFolder.appending(path: "mods/preloaded/packages/zero/manifest.toml").path)
                  && fm.fileExists(atPath: profile.gameFolder.appending(path: "assets/boxart.tga").path)
                  && fm.fileExists(atPath: profile.gameFolder.appending(path: "cache/mmx-source/saber-v1.bin").path)
                  && ProfileBuilder.Info.read(from: profile.folder)?.version == "2026.12.12.1")

        // 2. Rename
        model.rename(profile, to: "  Zero   Quest ")
        check("Profile rename trims and collapses spaces", profile.name == "Zero Quest", profile.name)

        // 3. No-saves backup error, then write password save + save state + custom config/mod state, then back up & restore
        let noSavesBackup = await model.backUpSaves(profile)
        check("backing up a profile with no saves reports SaveBackup.Failure.noSaves",
              noSavesBackup == nil && model.backupError == SaveBackup.Failure.noSaves.message,
              model.backupError ?? "")

        let playerConfig = "[General]\nSkipLauncher = 1\n"
        let playerSRM = Data("MMX_PASSWORD_SAVE_V1".utf8)
        let playerSRMBak = Data("MMX_PASSWORD_BAK_V1".utf8)
        let playerSlot = Data("MMX_SAVE_STATE_V1".utf8)
        let playerModState = "enabled = [\"zero\"]\n"
        try? Data(playerConfig.utf8).write(to: profile.gameFolder.appending(path: "config.ini"))
        try? playerSRM.write(to: profile.passwordSaveFile)
        try? playerSRMBak.write(to: profile.gameFolder.appending(path: "mmx-password.srm.bak"))
        try? fm.createDirectory(at: profile.savesFolder, withIntermediateDirectories: true)
        try? playerSlot.write(to: profile.savesFolder.appending(path: "slot0.state"))
        try? Data(playerModState.utf8).write(to: profile.gameFolder.appending(path: "mods/preloaded/state.toml"))

        let backupZip = await model.backUpSaves(profile)
        let backupsFolder = DataFolder.backups(for: profile.uuid)
        check("SaveBackup creates dated zip of mmx-password.srm and saves/",
              backupZip.map { fm.fileExists(atPath: $0.path) && $0.deletingLastPathComponent() == backupsFolder } == true,
              model.backupError ?? "")

        try? Data("MODIFIED_SRM".utf8).write(to: profile.passwordSaveFile)
        try? Data("MODIFIED_SLOT".utf8).write(to: profile.savesFolder.appending(path: "slot0.state"))
        if let backupZip {
            let restored = await model.restoreSaves(profile, from: backupZip)
            check("SaveBackup restore puts back mmx-password.srm and saves/ and creates before-restore backup",
                  restored
                      && (try? Data(contentsOf: profile.passwordSaveFile)) == playerSRM
                      && (try? Data(contentsOf: profile.savesFolder.appending(path: "slot0.state"))) == playerSlot
                      && ProfileBuilder.listBackups(in: backupsFolder).contains { $0.name.contains(String(localized: "before restore")) },
                  model.backupError ?? "")
        }

        // 4. Duplicate
        let copy = await model.duplicate(profile)
        check("Profile duplicate creates copy with saves and selects it",
              copy?.name == "Zero Quest \(String(localized: "Copy"))"
                  && model.currentProfile?.uuid == copy?.uuid
                  && copy.map { fm.fileExists(atPath: $0.passwordSaveFile.path) } == true,
              copy?.name ?? "none")
        if let copy {
            await model.delete(copy, keepSaves: false)
            check("Profile delete without keepSaves removes folder", !fm.fileExists(atPath: copy.folder.path))
        }
        model.selection = profile.uuid

        // 5. Rebuild in place preserves config.ini, mmx-password.srm, saves/, and mods/preloaded/state.toml
        let v2Build = makeFakeBuild(version: "2026.12.15.1", marker: "v2-crash", exitCode: 134)
        let rebuiltDir = try? ProfileBuilder.update(
            built: v2Build,
            in: profile.folder,
            info: ProfileBuilder.Info(game: .x1, version: "2026.12.15.1", installedAt: profile.installedAt, romSHA256: Game.x1.expectedSHA256)
        )
        check("ProfileBuilder.update updates binaries while preserving config.ini, mmx-password.srm, saves/, and state.toml",
              rebuiltDir != nil
                  && (try? String(contentsOf: profile.gameFolder.appending(path: "assets/boxart.tga"), encoding: .utf8)) == "asset=v2-crash"
                  && (try? String(contentsOf: profile.gameFolder.appending(path: "config.ini"), encoding: .utf8)) == playerConfig
                  && (try? Data(contentsOf: profile.passwordSaveFile)) == playerSRM
                  && (try? Data(contentsOf: profile.gameFolder.appending(path: "mmx-password.srm.bak"))) == playerSRMBak
                  && (try? Data(contentsOf: profile.savesFolder.appending(path: "slot0.state"))) == playerSlot
                  && (try? String(contentsOf: profile.gameFolder.appending(path: "mods/preloaded/state.toml"), encoding: .utf8)) == playerModState)

        // 6. Launch via GameRunner with archived ROM -> TemporaryROM unpacked, non-zero exit detected, TemporaryROM cleaned, report zip excludes ROM
        let romData = syntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x11)
        let romSHA = ROMCheck.sha256(of: romData)
        let romSfc = tempRoot.appending(path: "mmx.sfc")
        let romZip = tempRoot.appending(path: "mmx.zip")
        try? romData.write(to: romSfc)
        _ = try? await Zip.pack(files: [romSfc], to: romZip)
        let romSource = RomSource(game: .x1, url: romZip, kind: .zip, member: "mmx.sfc", sha256: romSHA)
        model.context.insert(romSource)
        try? model.context.save()

        await model.play()
        for _ in 0..<100 where model.isPlaying {
            try? await Task.sleep(for: .milliseconds(50))
        }
        let leftoverROMs = (try? fm.contentsOfDirectory(atPath: DataFolder.runROM.path)) ?? []
        check("GameRunner records play stats, captures crash status 134, and cleans TemporaryROM",
              profile.lastPlayedAt != nil
                  && model.lastGameFailure?.status == 134
                  && leftoverROMs.isEmpty,
              "status=\(String(describing: model.lastGameFailure?.status)) runROM=\(leftoverROMs.count)")

        // Put a decoy ROM in gameFolder to verify GameReport never includes it.
        try? Data("DECOY_ROM".utf8).write(to: profile.gameFolder.appending(path: "mmx.sfc"))
        try? Data("{\"ok\":false}".utf8).write(to: profile.gameFolder.appending(path: "last_run_report.json"))
        let reportZip = await model.reportProblem(reveal: false)
        let reportEntries = reportZip.flatMap { try? Zip.names($0) } ?? []
        check("GameReport zip includes about.txt, session log, config.ini, last_run_report.json, and excludes ROMs",
              reportEntries.contains("about.txt")
                  && reportEntries.contains("config.ini")
                  && reportEntries.contains("last_run_report.json")
                  && !reportEntries.contains("mmx.sfc"),
              reportEntries.joined(separator: ", "))
        if let reportZip { try? fm.removeItem(at: reportZip) }

        // 7. Delete with keepSaves moves saves & settings to Kept Saves
        await model.delete(profile, keepSaves: true)
        var keptFolder: URL?
        if case .kept(_, let folder) = model.profileMessage { keptFolder = folder }
        check("Profile delete with keepSaves preserves saves/, mmx-password.srm, config.ini, and state.toml in Kept Saves",
              !fm.fileExists(atPath: profile.folder.path)
                  && keptFolder.map {
                      fm.fileExists(atPath: $0.appending(path: "saves/slot0.state").path)
                          && fm.fileExists(atPath: $0.appending(path: "mmx-password.srm").path)
                          && fm.fileExists(atPath: $0.appending(path: "config.ini").path)
                          && fm.fileExists(atPath: $0.appending(path: "mods/preloaded/state.toml").path)
                  } == true,
              keptFolder?.path ?? "none")
        if let keptFolder { try? fm.removeItem(at: keptFolder) }
    }

    private static func checkDonorROMWiringAndCleanup(model: AppModel) async {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-donor-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: tempRoot)
            try? model.context.delete(model: Profile.self)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()
            model.lastGameFailure = nil
            model.playFailure = nil
            model.selection = nil
        }

        // 1. ModState preserves [mods], [[package]], and comments while updating/clearing [[shared_resource]]
        let stateCheckDir = tempRoot.appending(path: "state-check", directoryHint: .isDirectory)
        let stateCheckURL = ModState.file(in: stateCheckDir)
        try? fm.createDirectory(at: stateCheckURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let seededToml = """
        # Keep this header
        [mods]
        enabled = ["megaman-x.character.zero", "megaman-x.weapons.x2"]

        [[package]]
        id = "megaman-x.weapons.x2"
        key = "not-donor"
        """
        try? seededToml.write(to: stateCheckURL, atomically: true, encoding: .utf8)
        try? ModState.setSharedResources([
            "megaman-x.source.x2": "/tmp/mmx2 (USA).sfc",
            "megaman-x.source.x3": "/tmp/mmx3 (USA).sfc",
        ], in: stateCheckURL)
        try? ModState.setSharedResources(["megaman-x.source.x2": nil], in: stateCheckURL)
        let afterModStateText = (try? String(contentsOf: stateCheckURL, encoding: .utf8)) ?? ""
        let afterModStateMap = ModState.sharedResources(in: stateCheckURL)
        check("ModState updates and clears [[shared_resource]] without clobbering [mods] or [[package]]",
              afterModStateMap == ["megaman-x.source.x3": "/tmp/mmx3 (USA).sfc"]
                  && afterModStateText.contains("# Keep this header")
                  && afterModStateText.contains("enabled = [\"megaman-x.character.zero\", \"megaman-x.weapons.x2\"]")
                  && afterModStateText.contains("key = \"not-donor\""),
              afterModStateText)

        // 2. Launch X1 profile with archived .zip X2 donor + plain .sfc X3 donor
        let profile = Profile(name: "Donor Wiring Test", gameVersion: BuildRecipe.x1.version, game: .x1)
        model.context.insert(profile)
        model.selection = profile.uuid

        let gameDir = profile.gameFolder
        let modsDir = gameDir.appending(path: "mods/preloaded", directoryHint: .isDirectory)
        try? fm.createDirectory(at: profile.savesFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: modsDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: profile.folder) }

        let profileStateURL = ModState.file(in: gameDir)
        let observedStateURL = gameDir.appending(path: "observed-state.toml")
        let observedX2Marker = gameDir.appending(path: "x2-existed.txt")
        try? """
        [mods]
        enabled = ["megaman-x.character.zero"]
        """.write(to: profileStateURL, atomically: true, encoding: .utf8)

        let execScript = """
        #!/bin/sh
        cp "\(profileStateURL.path)" "\(observedStateURL.path)"
        x2_path=$(awk -F'"' '/megaman-x\\.source\\.x2/ {found=1; next} found && /^path =/ {print $2; exit}' "\(profileStateURL.path)")
        if [ -n "$x2_path" ] && [ -f "$x2_path" ]; then
          echo "ok" > "\(observedX2Marker.path)"
        fi
        exit 0
        """
        try? Data(execScript.utf8).write(to: profile.executable)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: profile.executable.path)

        let x1Data = syntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x11)
        let x1Sfc = tempRoot.appending(path: "mmx.sfc")
        try? x1Data.write(to: x1Sfc)
        model.context.insert(RomSource(game: .x1, url: x1Sfc, kind: .file, sha256: ROMCheck.sha256(of: x1Data)))

        let x2Data = syntheticLoROM(title: "MEGAMAN X2", country: 1, version: 0, fill: 0x22)
        let x2Sfc = tempRoot.appending(path: "mmx2.sfc")
        let x2Zip = tempRoot.appending(path: "mmx2.zip")
        try? x2Data.write(to: x2Sfc)
        _ = try? await Zip.pack(files: [x2Sfc], to: x2Zip)
        model.context.insert(RomSource(game: .x2, url: x2Zip, kind: .zip, member: "mmx2.sfc", sha256: ROMCheck.sha256(of: x2Data)))

        let x3Data = syntheticLoROM(title: "MEGAMAN X3", country: 1, version: 0, fill: 0x33)
        let x3Sfc = tempRoot.appending(path: "mmx3.sfc")
        try? x3Data.write(to: x3Sfc)
        model.context.insert(RomSource(game: .x3, url: x3Sfc, kind: .file, sha256: ROMCheck.sha256(of: x3Data)))
        try? model.context.save()

        await model.play()
        for _ in 0..<100 where model.isPlaying {
            try? await Task.sleep(for: .milliseconds(50))
        }

        func normalizePath(_ path: String) -> String {
            let std = URL(fileURLWithPath: path).standardizedFileURL.path
            return std.hasPrefix("/private/tmp/") ? String(std.dropFirst("/private".count)) : std
        }
        let expectedX3Path = normalizePath(x3Sfc.path)
        let observedDuringRun = ModState.sharedResources(in: observedStateURL)
        let duringX2 = observedDuringRun["megaman-x.source.x2"] ?? ""
        let duringX3 = normalizePath(observedDuringRun["megaman-x.source.x3"] ?? "")
        let x2ExistedDuringRun = fm.fileExists(atPath: observedX2Marker.path)
        let afterExit = ModState.sharedResources(in: profileStateURL)
        let afterExitX3 = normalizePath(afterExit["megaman-x.source.x3"] ?? "")
        let runROMLeftovers = (try? fm.contentsOfDirectory(atPath: DataFolder.runROM.path)) ?? []

        check("X1 play wires archived X2 donor into TemporaryROM and plain X3 donor in place, then cleans up on exit",
              x2ExistedDuringRun
                  && GameLaunch.isPath(duringX2, inside: DataFolder.runROM)
                  && duringX3 == expectedX3Path
                  && afterExit["megaman-x.source.x2"] == nil
                  && afterExitX3 == expectedX3Path
                  && runROMLeftovers.isEmpty,
              "x2Existed=\(x2ExistedDuringRun) duringX2=\(duringX2) duringX3=\(duringX3) expectedX3=\(expectedX3Path) after=\(afterExit) leftovers=\(runROMLeftovers.count)")

        // 3. Startup leftover cleanup clears dangling RunROM path from state.toml and removes temp folder
        if let crashedROM = try? TemporaryROM.write(x2Data, name: "mmx2.sfc", root: DataFolder.runROM) {
            try? ModState.setSharedResources(["megaman-x.source.x2": crashedROM.url.path], in: profileStateURL)
        } else {
            check("created simulated crash TemporaryROM", false)
        }

        GameLaunch.removeLeftoverDonorState(in: DataFolder.profiles, temporaryRoot: DataFolder.runROM)
        GameLaunch.removeLeftoverROMs(in: DataFolder.runROM)

        let afterStartupCleanup = ModState.sharedResources(in: profileStateURL)
        let afterStartupX3 = normalizePath(afterStartupCleanup["megaman-x.source.x3"] ?? "")
        let runROMAfterStartup = (try? fm.contentsOfDirectory(atPath: DataFolder.runROM.path)) ?? []
        check("startup cleanup deletes leftover RunROM folders and clears dangling donor paths in state.toml",
              afterStartupCleanup["megaman-x.source.x2"] == nil
                  && afterStartupX3 == expectedX3Path
                  && runROMAfterStartup.isEmpty,
              "after=\(afterStartupCleanup) expectedX3=\(expectedX3Path) leftovers=\(runROMAfterStartup.count)")
    }

    private static func checkRecipeUpdateAndRebuildBanner(model: AppModel) async {
        let fm = FileManager.default
        let tempRoot = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-recipe-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: tempRoot)
            try? fm.removeItem(at: DataFolder.recipeUpdateCache)
            try? model.context.delete(model: Profile.self)
            try? model.context.save()
            model.recipeUpdateCache = RecipeUpdateCheck.Cache()
            model.selection = nil
        }

        // 1. Daily cache write/read in /tmp
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var cache = RecipeUpdateCheck.Cache()
        for game in Game.allCases {
            if let recipe = BuildRecipe.current(for: game) {
                cache.set(RecipeUpdateCheck.GameSnapshot(
                    game: game,
                    recipeVersion: recipe.version,
                    pinnedCommit: recipe.commit,
                    engine: EngineUpdateState(pinnedCommit: recipe.commit, checkedAt: now),
                    checkedAt: now
                ))
            }
        }
        try? RecipeUpdateCheck.write(cache, to: DataFolder.recipeUpdateCache)
        let loaded = RecipeUpdateCheck.read(from: DataFolder.recipeUpdateCache)
        check("recipe update cache writes and reads daily snapshots in /tmp",
              loaded == cache
                  && !RecipeUpdateCheck.isDue(for: .x1, in: loaded, now: now.addingTimeInterval(600))
                  && RecipeUpdateCheck.isDue(for: .x1, in: loaded, now: now.addingTimeInterval(RecipeUpdateCheck.interval + 10)))

        // 2. Outdated profile shows Rebuild banner and updates cleanly in /tmp while keeping saves, config.ini, and mods
        let outdated = Profile(name: "Outdated X1", gameVersion: "2026.12.01.1", game: .x1)
        model.context.insert(outdated)
        try? model.context.save()
        model.selection = outdated.uuid
        SeedData.seedProfileFiles(for: outdated)
        defer { try? fm.removeItem(at: outdated.folder) }

        let customConfig = "[General]\nSkipLauncher = 1\n"
        let customSRM = Data("KEEP_THIS_SAVE".utf8)
        let customModState = "enabled = [\"megaman-x.character.zero\"]\n"
        try? Data(customConfig.utf8).write(to: outdated.gameFolder.appending(path: "config.ini"))
        try? customSRM.write(to: outdated.passwordSaveFile)
        try? Data(customModState.utf8).write(to: outdated.gameFolder.appending(path: "mods/preloaded/state.toml"))

        let available = model.availableRecipeUpdate(for: outdated)
        check("outdated profile offers newer tested recipe for Rebuild banner",
              available == BuildRecipe.x1,
              "available=\(String(describing: available?.version))")

        // Stage a fake rebuilt binary matching BuildRecipe.x1 and apply ProfileBuilder.update
        let staged = tempRoot.appending(path: "rebuilt-x1", directoryHint: .isDirectory)
        let mods = staged.appending(path: "mods/preloaded", directoryHint: .isDirectory)
        let assets = staged.appending(path: "assets", directoryHint: .isDirectory)
        let cacheDir = staged.appending(path: "cache/mmx-source", directoryHint: .isDirectory)
        try? fm.createDirectory(at: mods, withIntermediateDirectories: true)
        try? fm.createDirectory(at: assets, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let exec = staged.appending(path: Game.x1.executableName)
        try? Data("#!/bin/sh\nexit 0\n".utf8).write(to: exec)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exec.path)
        let cfg = staged.appending(path: "config.ini")
        try? Data("[General]\nSkipLauncher = 0\n".utf8).write(to: cfg)

        let built = GameBuilder.BuiltGame(
            recipe: .x1,
            root: staged,
            executable: exec,
            modsPreloaded: mods,
            configINI: cfg,
            assets: assets,
            mmxSourceCache: cacheDir
        )
        let updated = try? ProfileBuilder.update(
            built: built,
            in: outdated.folder,
            info: ProfileBuilder.Info(game: .x1, version: BuildRecipe.x1.version, installedAt: outdated.installedAt, romSHA256: Game.x1.expectedSHA256)
        )
        outdated.gameVersion = BuildRecipe.x1.version
        try? model.context.save()

        check("rebuilding outdated profile updates version, clears Rebuild banner, and keeps saves, config.ini, and mods",
              updated != nil
                  && model.availableRecipeUpdate(for: outdated) == nil
                  && (try? String(contentsOf: outdated.gameFolder.appending(path: "config.ini"), encoding: .utf8)) == customConfig
                  && (try? Data(contentsOf: outdated.passwordSaveFile)) == customSRM
                  && (try? String(contentsOf: outdated.gameFolder.appending(path: "mods/preloaded/state.toml"), encoding: .utf8)) == customModState)

        // 3. An upstream release newer than the pin is offered, and Rebuild and Try Again keep to it
        check("a profile with the tested recipe is offered nothing", !model.hasUpdate(for: outdated))
        SeedData.offerEngineUpdate(model: model)
        let offer = model.updateOffer(for: outdated)
        check("a newer upstream release is offered with the notes of every release since the profile's",
              offer?.engine?.tag == "v2.4.21" && offer?.notes.map(\.tag) == ["v2.4.21", "v2.4.20"] && offer?.installedRelease == "v2.4.19",
              "\(String(describing: offer))")
        let update = offer?.engine
        check("the update builds the release's own commit",
              model.recipe(for: .x1, rebuilding: outdated, update: update)?.commit == update?.commit)

        outdated.gameVersion = "v2.4.21"
        try? ProfileBuilder.Info(game: .x1, version: "v2.4.21", commit: update?.commit).write(to: outdated.folder)
        check("a profile updated to that release is up to date, and Rebuild keeps the release",
              !model.hasUpdate(for: outdated)
                  && model.recipe(for: .x1, rebuilding: outdated, update: nil)?.commit == update?.commit)

        model.install = InstallState(game: .x1, version: "v2.4.21", failure: "test", target: UUID(), update: update)
        model.retryInstall()
        check("Try Again never builds a new profile in place of a deleted one", model.install == nil && model.installTask == nil)
    }

    private static func checkROMVerificationAndCrossGameSlots(model: AppModel) async {
        let fm = FileManager.default
        let folder = URL(fileURLWithPath: "/tmp/MMXLauncherPlus-self-roms-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: folder)
            try? model.context.delete(model: RomSource.self)
            try? model.context.save()
            model.welcomeStates.removeAll()
            model.crossGameNotice = nil
        }

        // Invalid ROM file refusal
        let invalidURL = folder.appending(path: "NotAROM.sfc")
        try? Data(repeating: 0, count: 256 * 1024).write(to: invalidURL)
        model.sidebar = .x1
        await model.choose(invalidURL, on: .x1)
        check("invalid ROM is refused with notROM",
              model.welcomeState(for: .x1) == .failed(.notROM, invalidURL.lastPathComponent),
              "\(model.welcomeState(for: .x1))")
        check("refused ROM is not saved to SwiftData", model.rom(for: .x1) == nil)
        try? await Task.sleep(for: .milliseconds(200))
        check("ROM refusal is logged",
              model.log.entries.contains { $0.source == "ROM" && $0.level == .warning })

        // Synthetic unheadered vs 512-byte SMC headered ROM verification & .zip archive reading
        let x1Data = syntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x11)
        let x1Headered = Data(repeating: 0xAA, count: 512) + x1Data
        let x2Data = syntheticLoROM(title: "MEGAMAN X2", country: 1, version: 0, fill: 0x22)
        let expectedHashes: [Game: String] = [
            .x1: ROMCheck.sha256(of: x1Data),
            .x2: ROMCheck.sha256(of: x2Data),
        ]

        let headerlessResult = try? ROMCheck.verify(data: x1Data, expectedGame: .x1, expectedHashes: expectedHashes)
        let headeredResult = try? ROMCheck.verify(data: x1Headered, expectedGame: .x1, expectedHashes: expectedHashes)
        check("headerless and 512-byte headered ROMs produce matching SHA-256 and CRC32",
              headerlessResult?.hasCopierHeader == false
                  && headeredResult?.hasCopierHeader == true
                  && headerlessResult?.sha256 == headeredResult?.sha256
                  && headerlessResult?.crc32 == headeredResult?.crc32)

        let smcURL = folder.appending(path: "mmx.smc")
        let zipURL = folder.appending(path: "mmx2.zip")
        try? x1Headered.write(to: smcURL)
        let x2SfcURL = folder.appending(path: "mmx2.sfc")
        try? x2Data.write(to: x2SfcURL)
        _ = try? await Zip.pack(files: [x2SfcURL], to: zipURL)

        let verifiedSMC = try? await ROMCheck.verify(url: smcURL, expectedGame: .x1, expectedHashes: expectedHashes)
        let verifiedZip = try? await ROMCheck.verify(url: zipURL, expectedGame: .x1, expectedHashes: expectedHashes)
        check("zip archive ROM is verified in memory with cross-game detection",
              verifiedSMC?.game == .x1 && verifiedSMC?.hasCopierHeader == true
                  && verifiedZip?.game == .x2 && verifiedZip?.kind == .zip && verifiedZip?.member == "mmx2.sfc")

        // Cross-game RomSource persistence on X1's page
        if let verifiedSMC, let verifiedZip {
            model.saveVerifiedROM(verifiedSMC, droppedOn: .x1)
            model.saveVerifiedROM(verifiedZip, droppedOn: .x1)
            check("dropping X2 ROM on X1 page stores X2 without overwriting X1",
                  model.rom(for: .x1)?.sha256 == verifiedSMC.sha256
                      && model.rom(for: .x1)?.hasCopierHeader == true
                      && model.rom(for: .x2)?.sha256 == verifiedZip.sha256
                      && model.rom(for: .x2)?.kind == .zip
                      && model.crossGameNotice?.savedGame == .x2
                      && model.crossGameNotice?.pageGame == .x1)

            model.saveVerifiedROM(verifiedSMC, droppedOn: .x3)
            check("dropping X1 ROM on X3 page updates X1 slot and preserves X2",
                  model.rom(for: .x1)?.sha256 == verifiedSMC.sha256
                      && model.rom(for: .x2)?.sha256 == verifiedZip.sha256
                      && model.crossGameNotice?.savedGame == .x1
                      && model.crossGameNotice?.pageGame == .x3)

            model.removeROM(for: .x2)
            check("removing X2 ROM leaves X1 ROM intact",
                  model.rom(for: .x2) == nil && model.rom(for: .x1)?.sha256 == verifiedSMC.sha256)
        } else {
            check("verified SMC and ZIP results produced", false)
        }
    }

    private static func syntheticLoROM(title: String, country: UInt8, version: UInt8, fill: UInt8) -> Data {
        var data = Data(repeating: fill, count: 256 * 1024)
        let padded = title.padding(toLength: 21, withPad: " ", startingAt: 0)
        for (idx, byte) in padded.utf8.prefix(21).enumerated() {
            data[0x7FC0 + idx] = byte
        }
        data[0x7FD9] = country
        data[0x7FDB] = version
        data[0x7FDC] = 0x34
        data[0x7FDD] = 0x12
        data[0x7FDE] = 0xCB
        data[0x7FDF] = 0xED
        return data
    }
}
