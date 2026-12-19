# MMX Launcher Plus (`MMXLauncherPlus`)

A native Apple silicon Mac launcher in SwiftUI that builds, updates, and plays `mstan`'s `snesrecomp` static
recompilations of the SNES *Mega Man X* trilogy (*Mega Man X*, *Mega Man X2*, and *Mega Man X3*) on the player's
own Mac from their own `.sfc`/`.smc` ROMs, keeping saves, settings, and mods isolated across profiles. A sibling of
SM Launcher Plus, Metroid Advance Launcher Plus, Chrono Launcher Plus, and Oracle Launcher Plus.

Shared rules for my Mac apps (build and check, design rules, skills, git):
@~/.claude/mac-app-conventions.md

Shared rules for how every project is laid out and named:
@~/.claude/project-layout.md

## Layout

- `Sources/MMXLauncherPlus/` the app. `App.swift` has the window, menus, and `Models.swift` has SwiftData models and `Store`.
- `Sources/MMXLauncherPlusKit/` the SNES / `snesrecomp` logic: the trilogy games (`Game.swift`), save layout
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
- **PolyForm Noncommercial 1.0.0.** Upstream `MegaManXSNESRecomp`, `MegaManX2Recomp`, `MegamanX3SNESRecomp`, and
  `snesrecomp` are licensed under PolyForm Noncommercial 1.0.0; `MMXLauncherPlus` is MIT and ships no ROMs,
  generated C, or copyrighted assets.

## Checks specific to this app

- `APP_SNAPSHOT_CONTROLLER="Pro Controller;Stadia Controller" tools/snap.sh` shows Settings › Controls as with those
  controllers connected, the first in use (ControllerKit guesses the family from the name); empty for none.
  `APP_SNAPSHOT_PRESSED=right,l1` holds buttons down.
- Never test against the real database, `~/Library/Application Support/MMXLauncherPlus/MMXLauncherPlus.store`.
- Never copy, ship, upload, or download any ROM, copyrighted Capcom art, or code generated from a ROM.
- Run `swift test --scratch-path ~/Library/Developer/MMXLauncherPlus/test-build`, `./build.sh`, `tools/selftest.sh`,
  `tools/l10n-check.sh`, `tools/grid-lint.sh`, `tools/snap.sh`, and `swift tools/check-layout.swift /tmp/MMXLauncherPlus-shots/*-layout.json`.
