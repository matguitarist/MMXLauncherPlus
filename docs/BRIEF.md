# MMX Launcher Plus (`MMXLauncherPlus`)

A native Apple silicon Mac launcher in SwiftUI that builds, updates, and plays `mstan`'s static recompilations of *Mega Man X* to *X3* (SNES, `snesrecomp`) and *Mega Man X4* to *X6* (PlayStation, `psxrecomp`) on the player's own Mac from their own `.sfc`/`.smc` ROMs and `.chd`/`.cue`/`.bin` discs, keeping saves, settings, and mods isolated across profiles.

App name in the UI: **MMX Launcher Plus**, sibling of SM Launcher Plus, Metroid Advance Launcher Plus, Chrono Launcher Plus, and Oracle Launcher Plus.
Bundle id: `com.mathieuares.mmxlauncherplus`. Folder and package: `MMXLauncherPlus` (`~/Developer/macos/launchers/MMXLauncherPlus`).

## Replaces

Cloning `MegaManXSNESRecomp` (and `MegaManX2Recomp` / `MegamanX3SNESRecomp`) with recursive submodules, installing Rust/Python/Pillow/CMake/Ninja by hand, running `build_game.py`, wiring X2/X3 donor ROM paths for X1 mods, and juggling `config.ini`, password saves, and save states across runs. Upstream ships Windows and Linux only.

## Main jobs

1. **Set up ROMs once:** pick and verify your own *Mega Man X* (USA Rev 1), *Mega Man X2* (USA), and *Mega Man X3* (USA) ROMs (plain `.sfc`/`.smc`, headered or unheadered, or inside `.zip`/`.7z`) without copying or uploading them. X2 and X3 ROMs serve as donor ROMs for X1 mods in M1 and become playable games in M2.
2. **Build locally on Mac:** fetch pinned sources, prepare isolated build tools (CMake, Ninja, standalone Python + Pillow, Rust `snesrecomp-analyze`), generate and compile the native arm64 executable with statically-linked SDL3 (no Homebrew), and verify it links only macOS system libraries.
3. **Play with profiles and saves:** one big Play button per game, isolated per-profile `config.ini`, password saves (`mmx-password.srm`), save states, automatic save backups, crash detection, and problem-report export.
4. **Configure and mod:** tune Display (widescreen, aspect, scaling, renderer), Sound, Controls (P1/P2 keyboard & gamepad), and X1's built-in mod options (Zero, Saber Zero, Co-op, X2/X3 weapons & armor, Boss Rush, MSU-1, damage multipliers) with verified X2/X3 donor ROMs wired in automatically.

## Data

- **Game** (code, not data): `.x1` (*Mega Man X*), `.x2` (*Mega Man X2*), `.x3` (*Mega Man X3*) — ROM identity (SHA-256, CRC32, size, mapping), repo & executable name, save layout, availability (`playable` vs `donorOnly` until M2), and build recipe.
- **PlayStation games** (`.x4`, `.x5`, `.x6`): the same records; a CHD is also unpacked into `<DataFolder>/Discs/<game>/`. Their settings and mods live in the port's own menu.
- **RomSource** (SwiftData): `game`, `path`, security-scoped `bookmark`, `kind` (`.file`, `.zip`, `.7z`), `member`, `sha256`, `hasCopierHeader`, `checkedAt`. Never copied permanently.
- **Profile** (SwiftData): `uuid`, `game`, `name`, `gameVersion` (recipe version), `installedAt`, `lastPlayedAt`, `playTime`.
- **BuildRecipe** (code + optional remote update JSON): recipe version, title repo + pinned commit, `snesrecomp` commit, `recomp-ui` commit, tool versions (CMake, Ninja, standalone Python, Pillow) with SHA-256.
- Per-profile files in `<DataFolder>/Profiles/<uuid>/game/`: built executable, staged `mods/preloaded/`, `config.ini`, `mmx-password.srm` (+ `.bak`), `saves/`, `cache/`, `logs/`.

## Platforms

Mac (Apple silicon, macOS 26) — Swift 6, SwiftUI, SwiftPM (`MMXLauncherPlus` app + `MMXLauncherPlusKit` library), using house kits (`AppShellKit`, `LauncherKit`, `LogKit`, `ProcessKit`, `ArchiveKit`, `DownloadKit`, `FileKit`, `AppTestKit`, `AchievementsKit`, and `Sparkle`).

## Shape

One sidebar window (**Games**: Mega Man X to Mega Man X6; **Profiles**; **Log**) plus a grouped **Settings** window (General, Display, Sound, Controls, Appearance, Updates). Local data in `~/Library/Application Support/MMXLauncherPlus`, works offline once built, no accounts (optional RetroAchievements sign-in).

## System hooks

- GameController framework for live controller detection in Settings › Controls.
- Local `NSEvent` key monitor for recording keyboard bindings.
- Sparkle for launcher updates; Keychain (via `AchievementsKit`/`FileKit`) for optional RetroAchievements token.

## Reference

Modeled on `MetroidAdvanceLauncherPlus` and `zOracleLauncherPlus` (multi-game build-on-Mac flow) and `SMLauncherPlus` (SNES ROM header stripping & mod donor files). Research: `docs/research/recomp.md`.

## Look

Native macOS 26 Liquid Glass with an X-Buster cobalt blue brand accent (when Mac accent is Multicolor). Ships no Capcom art; optional player-owned SNES media folder art read in place. English and French throughout. _Accent decided by the agent._

## Not in version one (M1)

- Building and playing Mega Man X2 and Mega Man X3 (deferred to M2; their ROM slots and sidebar pages exist in M1 so X1 mods can use them right away).
- Rockman X (JP) variant builds.
- In-game RetroAchievements earning (progress display via `AchievementsKit` in M2; `rcheevos` runtime is upstream).
- Bundling ROMs, generated C code, extracted donor caches, or copyrighted Capcom assets.
