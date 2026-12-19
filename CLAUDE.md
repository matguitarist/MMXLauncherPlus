# MMX Launcher Plus (`MMXLauncherPlus`)

A native Apple silicon Mac launcher in SwiftUI that builds, updates, and plays `mstan`'s static recompilations of
*Mega Man X* to *X3* (SNES, `snesrecomp`) and *Mega Man X4* to *X6* (PlayStation, `psxrecomp`) on the player's
own Mac from their own `.sfc`/`.smc` ROMs and `.chd`/`.cue`/`.bin` discs, keeping saves, settings, and mods isolated across profiles. A sibling of
SM Launcher Plus, Metroid Advance Launcher Plus, Chrono Launcher Plus, and Oracle Launcher Plus.

Shared rules for my Mac apps (build and check, design rules, skills, git):
@~/.claude/mac-app-conventions.md

Shared rules for how every project is laid out and named:
@~/.claude/project-layout.md

## Layout

- `Sources/MMXLauncherPlus/` the app. `App.swift` has the window, menus, and `Models.swift` has SwiftData models and `Store`.
- `Vendor/libchdr` reads CHD discs (see `Vendor/README.md`).
- `Sources/MMXLauncherPlusKit/` the `snesrecomp` and `psxrecomp` logic: the games (`Game.swift`), save layout
  (`SaveLayout+Game.swift`), and credits (`Credits.swift`).
  Tests in `Tests/MMXLauncherPlusKitTests/`.
- Shared kits: `AppShellKit`, `LauncherKit`, `LogKit`, `ProcessKit`, `ArchiveKit`, `DownloadKit`, `FileKit`,
  `AppTestKit`, `AchievementsKit`, and `Sparkle`.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/MMXLauncherPlus.app`.
- Release: `tools/release.sh <version>` (settings in `release.conf`, version in `Info.plist.in`). Use the `mac-release` skill.
- `docs/` the brief (`BRIEF.md`), user stories (`STORIES.md`), and research (`research/recomp.md`).

## How `snesrecomp` differs

- **Three SNES games, one pipeline (`RetroPortingToolKit/snesrecomp`).** `Game.x1` (*Mega Man X*), `Game.x2`
  (*Mega Man X2*), and `Game.x3` (*Mega Man X3*). In M1, X1 is playable and X2/X3 serve as donor ROM slots for
  X1 mods (`megaman-x.source.x2`, `megaman-x.source.x3`); X2 and X3 become playable in M2.
- **Static SDL3, no Homebrew.** `snesrecomp` builds SDL3 statically alongside `snesrecomp-analyze` (Rust) and
  uses standalone Python + Pillow 12.3.0 at build time.
- **Per-profile isolation.** Each profile owns `<DataFolder>/Profiles/<uuid>/game/` with `config.ini`,
  `mmx-password.srm` (+ `.bak`), `saves/`, `mods/preloaded/`, `cache/`, and `logs/`.
- **Two kinds of update.** A newer pinned recipe (`BuildRecipe`, number `2026.12.19.1`, tested here) is offered first; then an
  upstream release ahead of the pinned commit (`LauncherKit.EngineUpdateCheck`, the version is its tag, `v2.4.20`).
  When moving a pin, set `release` too and add the old recipe number to `BuildRecipe.release(ofVersion:game:)`.
- **PolyForm Noncommercial 1.0.0.** Upstream `MegaManXSNESRecomp`, `MegaManX2Recomp`, `MegamanX3SNESRecomp`,
  `MegaManX5Recomp`, `MegaManX6Recomp`, `snesrecomp`, and `psxrecomp` (but not `MegaManX4Recomp`, MIT) are licensed under PolyForm Noncommercial 1.0.0; `MMXLauncherPlus` is MIT and ships no ROMs,
  generated C, or copyrighted assets.

## How `psxrecomp` differs (X4, X5, X6: `Game.isDisc`)

- **The raw disc is the identity.** `DiscCheck` hashes every 2352-byte sector, never the CHD file. X6 needs v1.1; v1.0 is
  common and often named "(Rev 1)". A CHD is unpacked once into `<DataFolder>/Discs/<game>/`, since the port rehashes the
  disc at each start: 49 s from X4's CHD, 8 s from a .bin. Keep it.
- **Build** (`GameBuilder+Disc.swift`): take the boot program off the disc, `psxrecomp-game --config game.toml`, then CMake
  target `psx-runtime`. No Rust, no BIOS dump (OpenBIOS). `-DFMT_CONSTEVAL=` is needed with Xcode 26's clang. Sources must be
  a real git checkout with submodules.
- **The game folder is the port's working folder**: `saves/card1.mcd`, `settings.toml`, `keybinds.ini`, `input.ini`,
  `mods/state.toml`, `mods/installed/`. Display, sound, controls, and mods are set in the port's own menu (`--launcher`,
  the Game Menu button), not in Settings. X5 gets a `state.toml` that turns split-screen co-op off.
- **Updates**: X4 and X6 publish only prereleases, which `EngineUpdateCheck` ignores, so they only get tested recipes.

## Checks specific to this app

- Live disc builds: `APP_SELFTEST_BUILD=1 MMX_X4_DISC_PATH=… MMX_X5_DISC_PATH=… MMX_X6_DISC_PATH=… tools/selftest.sh`.

- `APP_SNAPSHOT_CONTROLLER="Pro Controller;Stadia Controller" tools/snap.sh` shows Settings › Controls as with those
  controllers connected, the first in use (ControllerKit guesses the family from the name); empty for none.
  `APP_SNAPSHOT_PRESSED=right,l1` holds buttons down.
- Never test against the real database, `~/Library/Application Support/MMXLauncherPlus/MMXLauncherPlus.store`.
- Never copy, ship, upload, or download any ROM, copyrighted Capcom art, or code generated from a ROM.
- Run `swift test --scratch-path ~/Library/Developer/MMXLauncherPlus/test-build`, `./build.sh`, `tools/selftest.sh`,
  `tools/l10n-check.sh`, `tools/grid-lint.sh`, `tools/snap.sh`, and `swift tools/check-layout.swift /tmp/MMXLauncherPlus-shots/*-layout.json`.
