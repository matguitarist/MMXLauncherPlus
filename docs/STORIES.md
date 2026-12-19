# MMX Launcher Plus — Stories

## M1 Mega Man X Core Loop & Trilogy ROM Slots (0.1.0)

### S-001 Scaffold the Mac app and shared kits
As the player, I can launch MMX Launcher Plus with its multi-game sidebar (Mega Man X, Mega Man X2, Mega Man X3, Profiles, Log), Settings window, Log viewer, and English/French localization.
Screens: play-x1, play-x2, play-x3, profiles, log, settings-general, settings-appearance, settings-updates
Acceptance:
- [unit] `MMXLauncherPlusKit` defines `Game` (`.x1`, `.x2`, `.x3`) with ROM identities, executables, and `SaveLayout.mmx`.
- [self] Store opens in `/tmp`, writes a log line, and refuses to run without `APP_STORE` in `/tmp`.
- [snap] Light and dark snapshots of all sidebar pages and Settings tabs pass `tools/grid-lint.sh`, `check-layout.swift`, and `tools/l10n-check.sh`.
Status: done

### S-002 Choose and verify X1, X2, and X3 ROMs
As the player, I drop or pick my own Mega Man X (USA Rev 1), Mega Man X2 (USA), or Mega Man X3 (USA) ROM (`.sfc`, `.smc`, `.zip`, or `.7z`, with or without a 512-byte copier header) and see clear feedback on whether it matches.
Screens: play-x1, play-x2, play-x3
Depends: S-001
Acceptance:
- [unit] Strips optional 512-byte SMC copier header before SHA-256 and CRC32 check for X1 (`b8f70a6e...`), X2 (`f3246755...`), and X3 (`65b03268...`).
- [unit] Reads a single `.sfc`/`.smc` out of `.zip` or `.7z` without copying the ROM permanently, and reports helpful errors for wrong revision (e.g. X1 v1.0) or wrong game.
- [self] Dropping X2 or X3 ROM on X1's page records it in the matching game's slot without overwriting X1.
- [snap] Welcome drop zone and donor ROM status pills render cleanly in light and dark mode.
Status: done

### S-003 Prepare isolated build tools for `snesrecomp`
As the player, the launcher downloads pinned CMake, Ninja, and standalone Python 3.12+ (with `Pillow==12.3.0`) and builds `snesrecomp-analyze` into `<buildRoot>/Tools/` so building needs only Apple Command Line Tools (and Rust/Cargo or a prebuilt ROM-free analyzer) and never Homebrew.
Screens: install
Depends: S-001
Acceptance:
- [unit] `BuildTools` verifies SHA-256 markers for CMake, Ninja, and standalone Python, and builds CMake args with `-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local`.
- [unit] Missing Command Line Tools or Cargo state returns a typed error with clear install guidance.
- [self] Tool status check runs cleanly in `/tmp`.
Status: done

### S-004 Build Mega Man X locally from pinned sources
As the player, I click Build Game on Mega Man X and the launcher fetches pinned `MegaManXSNESRecomp` (with `snesrecomp` and `recomp-ui`), runs `snesrecomp/tools/build_game.py --profile release --purpose player`, compiles the native arm64 executable with static SDL3, and verifies zero Homebrew dynamic links.
Screens: install
Depends: S-002, S-003
Acceptance:
- [unit] `BuildRecipe` pins `MegaManXSNESRecomp` (`d12988c9`) and submodule commits; `GameBuilder.checkLinks` rejects binaries linking `/opt/homebrew` or `/usr/local`.
- [unit] Temporary unpacked ROMs (from `.zip`/`.7z`) and generated C build trees are removed after the build finishes.
- [live] Building from a real Mega Man X (USA) (Rev 1) ROM produces a runnable arm64 `MegaManXSNESRecomp` binary.
Status: done

### S-005 Profiles, Play, crash reports, and password save backups
As the player, each built game becomes a profile I can launch, stop, time, rename, duplicate, rebuild in place, or delete, with automatic backups of `mmx-password.srm` and `saves/` and crash report zip export.
Screens: play-x1, profiles, saves, log-sheet
Depends: S-004
Acceptance:
- [unit] `ProfileBuilder.install` and `update` preserve `config.ini`, `mmx-password.srm`, `saves/`, and mod state on rebuild.
- [unit] `SaveBackup` creates dated zip backups, restores safely, and prunes old backups without touching ROMs.
- [self] Profiles can be created, renamed, duplicated, backed up, restored, and deleted in `/tmp`.
- [snap] Play page, Profiles page, Save Backups sheet, and Game Log sheet pass grid checks in light and dark mode.
Status: done

### S-006 Per-profile Display, Sound, and Controls settings (`config.ini`)
As the player, I configure widescreen, display aspect, window scale, fullscreen, linear filtering, sprite limits, audio, and P1/P2 keyboard & controller bindings per profile via `config.ini`.
Screens: settings-display, settings-sound, settings-controls
Depends: S-005
Acceptance:
- [unit] `GameSettings` reads and writes `MegaManXSNESRecomp`'s `config.ini` (`[General]`, `[Graphics]`, `[Sound]`, `[KeyMap]`, `[GamepadMap]`) without losing unknown keys or comments.
- [unit] Toggle for `SkipLauncher` lets the player boot straight into X1 or open the built-in `recomp-ui` menu.
- [snap] Settings › Display, Sound, and Controls tabs pass grid checks in light and dark mode.
Status: done

### S-007 Wire verified X2 and X3 donor ROMs into X1 mods
As the player, when I have verified my Mega Man X2 and/or Mega Man X3 ROMs in the launcher, they are automatically wired as `megaman-x.source.x2` and `megaman-x.source.x3` shared resources for X1's Zero, Saber Zero, Co-op, X2/X3 Weapons, and X2/X3 Armor mods (unpacked temporarily if archived, cleaned on exit).
Screens: play-x1, play-x2, play-x3
Depends: S-002, S-005
Acceptance:
- [unit] Mod state writer updates `[[shared_resource]]` entries for `megaman-x.source.x2` and `megaman-x.source.x3` without clobbering other mod settings.
- [unit] Archived `.zip`/`.7z` donor ROMs unpack via `TemporaryROM` before Play and are deleted on exit and next launch.
- [self] X2 and X3 pages show verified ROM status, donor-ready badge for X1 mods, and clear "Playable in next milestone" note.
Status: done

## M2 Mega Man X2 & X3 Playable + Mods & Polish (0.2.0)

### S-010 Build and play Mega Man X2 (`MegaManX2Recomp`)
As the player, I can build and play Mega Man X2 locally from my verified `mmx2.sfc` ROM using the same `snesrecomp` pipeline and shared cache, with isolated profiles and saves.
Screens: play-x2, install
Depends: S-004, S-005
Acceptance:
- [unit] `BuildRecipe` adds pinned `MegaManX2Recomp` recipe (`2f284a39`, LoROM + Cx4) sharing `<buildRoot>/Cache/snesrecomp`.
- [live] Building from a real Mega Man X2 (USA) ROM produces a working arm64 `MegaManX2SNESRecomp` binary.
Status: done

### S-011 Build and play Mega Man X3 (`MegamanX3SNESRecomp`)
As the player, I can build and play Mega Man X3 locally from my verified `mmx3.sfc` ROM using the same `snesrecomp` pipeline and shared cache, with isolated profiles and saves.
Screens: play-x3, install
Depends: S-004, S-005
Acceptance:
- [unit] `BuildRecipe` adds pinned `MegamanX3SNESRecomp` recipe (`fbe4ea82`, LoROM + Cx4) sharing `<buildRoot>/Cache/snesrecomp`.
- [live] Building from a real Mega Man X3 (USA) ROM produces a working arm64 `MegaManX3SNESRecomp` binary.
Status: done

### S-012 Native Mods sheet for X1/X2/X3 preloaded mods
As the player, I can toggle preloaded mods (Playable Zero + style, Co-op, Learner Mode, X2/X3 Weapons, X2/X3 Armor, Widescreen, Boss Rush, Damage Multipliers, MSU-1) right from the Mac launcher without opening the in-game ImGui menu.
Screens: mods
Depends: S-007
Acceptance:
- [unit] Mutually exclusive mods (`Add Zero` vs `X / Zero Co-op`) enforce exclusivity and surface missing donor ROM requirements clearly.
- [snap] Mods sheet passes grid checks in light and dark mode in English and French.
Status: done

### S-013 Game Art, RetroAchievements, Data Folder Move, and App Icon
As the player, I can show my own SNES media folder art per game, view softcore RetroAchievements progress for X1/X2/X3 via `AchievementsKit`, move the data folder to another disk via `FileKit`, and recognize the app by its Liquid Glass icon.
Screens: play-x1, play-x2, play-x3, settings-general
Depends: S-005
Acceptance:
- [unit] `GameArt` discovers SNES fanart, logos, 2dboxes, and manuals for X1, X2, and X3 in standard media roots.
- [self] Data folder move and RetroAchievements sample sheet pass self-test.
- [manual] `tools/icon_review.sh` renders cleanly across light, dark, and tinted looks.
Status: done

## M3 Updates & Release (0.3.0)

### S-020 Recipe update check and one-click profile rebuild
As the player, the launcher checks for newer tested build recipes for X1/X2/X3 and lets me rebuild an existing profile in one click while keeping saves, settings, and mods.
Screens: play-x1, play-x2, play-x3
Depends: S-005, S-010, S-011
Acceptance:
- [unit] Recipe update check caches daily and compares recipe versions per game.
- [self] Outdated profile shows Rebuild banner and updates cleanly in `/tmp`.
Status: done

### S-021 Sparkle signing, notarized DMG, and GitHub release
As the owner, I can ship signed, notarized releases of MMX Launcher Plus with `tools/release.sh`.
Screens: settings-updates
Depends: S-001, S-013
Acceptance:
- [manual] `tools/release.sh 0.1.0 --check` passes with Sparkle key, Developer ID, and `ares-notary`.
Status: done

## M4 Engine updates (0.5.0)

### S-030 Update a profile to the newest upstream release
As the player, I see on a game's Play page when its project published a new release, read what changed, and update my profile in one click, without waiting for a new version of the launcher.
Screens: play-x1, play-x2, play-x3, settings-updates
Depends: S-020
Acceptance:
- [unit] A release is offered only when it is ahead of the pinned commit (X3's last release is older than its pin), and never to a profile that has it or a newer one.
- [unit] Rebuild keeps a profile on its own release when that is newer than the pinned recipe.
- [self] A newer release is offered with the notes since the profile's, and Try Again never builds a second profile.
- [live] With the pin at v2.4.17, the check finds v2.4.19 on GitHub and builds it.
- [snap] The update banner renders in light and dark mode.
Status: done

## M5 PlayStation games (0.6.0)

### S-040 Build and play Mega Man X4, X5, and X6 from a PlayStation disc
As the player, I choose my own Mega Man X4, X5, or X6 disc (.chd, .cue with its .bin, or .bin), build its `psxrecomp` port, and play it with its memory cards, settings, and mods kept in a profile, as for the SNES games.
Screens: play-x4, play-x5, play-x6, settings-disc, settings-updates
Depends: S-004, S-005, S-030
Acceptance:
- [unit] A .chd, .cue, and .bin of the same disc match; another game, another region, 2048-byte sectors, an archive, a missing .bin, and X6 v1.0 are each refused with their own reason.
- [unit] A matching CHD is unpacked once, made again if it's gone, and never left half-written.
- [unit] A rebuild keeps memory cards, settings.toml, keybinds.ini, input.ini, mod choices, and installed mods; X5 starts with split-screen co-op off.
- [live] With `APP_SELFTEST_BUILD=1` and `MMX_X4_DISC_PATH`, `MMX_X5_DISC_PATH`, `MMX_X6_DISC_PATH`, each game is checked, built, started, and stopped.
- [manual] X6 builds and runs from a v1.1 disc.
- [snap] The pages render in light and dark mode.
Status: X4 and X5 done; X6 waits for a v1.1 disc

### S-041 Native settings and mods for the PlayStation games
As the player, I set display, sound, controls, and mods for X4, X5, and X6 in the launcher instead of in the game's own menu.
Screens: settings-display, settings-sound, settings-controls, mods
Depends: S-040
Acceptance:
- [unit] Reads and writes `settings.toml`, `keybinds.ini`, `input.ini`, and `mods/state.toml`, tested against files the ports wrote.
Status: todo
