import AppKit
import AppTestKit
import MMXLauncherPlusKit
import SwiftData
import SwiftUI

enum Snapshot {
    static func sheet() -> NSWindow? {
        NSApp.windows.first { $0.isSheet && $0.isVisible }
    }

    static func runIfRequested(model: AppModel, openSettings: OpenSettingsAction) {
        guard let run = SnapshotRun.requested(layoutData: { GridProbes.shared.layoutData(window: $0) }) else { return }
        Task {
            await run.start()
            await run.shootPages(SidebarItem.allCases.map(\.rawValue)) {
                model.sidebar = SidebarItem(rawValue: $0)!
            }

            // S-005 Play failure banner & Game Log sheet
            let x1Profile = model.profile(for: .x1)
            if let profile = x1Profile, run.wants("play-failed", in: "states") || run.wants("log-sheet", in: "sheets") {
                let gameLog = SeedData.seedGameLog(for: profile)
                model.sidebar = .x1
                model.forceWelcome = false
                model.lastGameFailure = GameFailure(
                    profile: profile.uuid,
                    log: gameLog,
                    status: 134,
                    pid: 4218,
                    gameFolder: profile.gameFolder,
                    newCrashFiles: ["crash_report_20261212.json"]
                )
                await run.shoot("play-failed", in: "states", settle: .seconds(0.8))

                if run.wants("log-sheet", in: "sheets") {
                    model.showGameLog(for: profile)
                    await run.forEachAppearance { look in
                        await run.pause(.seconds(1.2))
                        await run.capture("log-sheet", look, window: sheet())
                    }
                    model.logSheet = nil
                    await run.pause(.seconds(0.5))
                }
                model.lastGameFailure = nil
            }

            // S-005 Save Backups sheet
            if run.wants("saves", in: "sheets"), let profile = x1Profile {
                SeedData.seedProfileFiles(for: profile)
                let folder = DataFolder.backups(for: profile.uuid)
                if ProfileBuilder.listBackups(in: folder).isEmpty {
                    let yesterday = Date.now.addingTimeInterval(-86400)
                    _ = try? await ProfileBuilder.backupSaves(
                        gameFolder: profile.gameFolder,
                        into: folder,
                        profileName: profile.name,
                        label: String(localized: "before restore"),
                        date: yesterday
                    )
                    _ = try? await ProfileBuilder.backupSaves(
                        gameFolder: profile.gameFolder,
                        into: folder,
                        profileName: profile.name
                    )
                }
                model.sidebar = .x1
                model.forceWelcome = false
                model.backupsFor = profile
                model.backupMessage = String(localized: "Backed up as \(ProfileBuilder.listBackups(in: folder).first?.name ?? "").")
                await run.forEachAppearance { look in
                    await run.pause(.seconds(1.2))
                    await run.capture("saves", look, window: sheet())
                }
                model.backupsFor = nil
                model.backupMessage = nil
                await run.pause(.seconds(0.5))
            }

            if run.wants("mods"), let profile = x1Profile {
                model.sidebar = .x1
                model.forceWelcome = false
                model.modsFor = profile
                await run.forEachAppearance { look in
                    await run.pause(.seconds(1.0))
                    await run.capture("mods", look, window: sheet())
                }
                model.modsFor = nil
                await run.pause(.seconds(0.5))
            }

            // S-020 Outdated profile with Rebuild banner on Play page
            if let profile = x1Profile {
                let originalVersion = profile.gameVersion
                await run.shoot(
                    "play-update",
                    in: "states",
                    settle: .seconds(0.8),
                    show: {
                        model.sidebar = .x1
                        model.forceWelcome = false
                        profile.gameVersion = "2026.12.01.1"
                    },
                    hide: {
                        profile.gameVersion = originalVersion
                    }
                )
            }

            // S-030 A newer upstream release on the Play page and in Settings
            let checked = model.recipeUpdateCache
            await run.shoot(
                "play-engine-update",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.forceWelcome = false
                    SeedData.offerEngineUpdate(model: model)
                },
                hide: { model.recipeUpdateCache = checked }
            )

            // S-005 Running state on Play page
            await run.shoot(
                "play-running",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.forceWelcome = false
                    model.playStartedAt = Date.now.addingTimeInterval(-754)
                },
                hide: {
                    model.playStartedAt = nil
                }
            )

            // S-002 ROM verification states (with forceWelcome = true so WelcomePage renders even with a built profile)
            await run.shoot(
                "welcome-error",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.forceWelcome = true
                    model.crossGameNotice = nil
                    model.welcomeStates[.x1] = .failed(
                        .wrongRevisionOrPatched(
                            game: .x1,
                            title: "MEGAMAN X",
                            sha256: "e41f821b00000000000000000000000000000000000000000000000000000000",
                            crc32: 0x12345678,
                            reason: .otherRevision
                        ),
                        "Mega Man X (USA).sfc"
                    )
                },
                hide: {
                    model.welcomeStates[.x1] = model.rom(for: .x1) != nil ? .ready : .empty
                    model.forceWelcome = false
                }
            )

            await run.shoot(
                "welcome-cross-game",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.forceWelcome = true
                    model.crossGameNotice = CrossGameNotice(
                        savedGame: .x2,
                        pageGame: .x1,
                        fileName: "Mega Man X2 (USA).zip"
                    )
                },
                hide: {
                    model.crossGameNotice = nil
                    model.forceWelcome = false
                }
            )

            await run.shoot(
                "welcome-x1-verified",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    model.forceWelcome = true
                    model.crossGameNotice = nil
                    model.welcomeStates[.x1] = .ready
                },
                hide: {
                    model.forceWelcome = false
                }
            )

            // S-004 Install progress states
            await run.shoot(
                "install",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    var state = InstallState(game: .x1, version: BuildRecipe.x1.version)
                    state.step = .compile
                    state.compiled = 184
                    state.compileTotal = 312
                    state.logTail = [
                        "[181/312] Building C object CMakeFiles/MegaManXSNESRecomp.dir/generated/bank80.c.o",
                        "[182/312] Building C object CMakeFiles/MegaManXSNESRecomp.dir/generated/bank81.c.o",
                        "[183/312] Building C object CMakeFiles/MegaManXSNESRecomp.dir/src/mmx_renderer_native.c.o",
                        "[184/312] Building CXX object CMakeFiles/MegaManXSNESRecomp.dir/src/mmx_source_assets.cpp.o",
                    ]
                    model.install = state
                },
                hide: {
                    model.install = nil
                }
            )

            await run.shoot(
                "install-error",
                in: "states",
                settle: .seconds(0.8),
                show: {
                    model.sidebar = .x1
                    var state = InstallState(game: .x1, version: BuildRecipe.x1.version)
                    state.step = .compile
                    state.failure = GameBuilder.Failure.buildFailed(.compile, "").message
                    state.logTail = [
                        "snesrecomp/tools/build_game.py: compiling MegaManXSNESRecomp",
                        "clang: error: linker command failed with exit code 1",
                    ]
                    model.install = state
                },
                hide: {
                    model.install = nil
                }
            )

            if run.wants("settings") {
                // APP_SNAPSHOT_PAGES=settings,settings-disc: the tabs with a PlayStation profile, which only point to its menu.
                let playStation = run.wants("settings-disc") && !run.wants("settings-display") ? model.profile(for: .x4) : nil
                if let playStation {
                    model.activeGame = .x4
                    model.selection = playStation.uuid
                }
                await run.shootSettings(
                    tabs: SettingsTab.allCases.map(\.rawValue),
                    open: { openSettings() },
                    select: { model.settingsTab = SettingsTab(rawValue: $0)! }
                )
            }
            run.finish()
        }
    }
}
