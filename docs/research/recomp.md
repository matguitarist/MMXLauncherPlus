# Research: Mega Man X Trilogy (`snesrecomp`) on Apple Silicon macOS

Date: 2026-12-12
Tags: `[V]` verified on this Mac, `[K]` known from upstream source/docs, `[U]` unverified / needs live ROM test.

## Upstream Projects

All three SNES *Mega Man X* static recompilations exist under `mstan` and share the same engine (`RetroPortingToolKit/snesrecomp`) and launcher UI submodule (`RetroPortingToolKit/recomp-ui`):

| Game | Repo | Pinned Tag / Commit (X1 2026-12-19, X2 and X3 2026-12-12) | Executable | ROM (`rom_identity.txt`) |
| --- | --- | --- | --- | --- |
| Mega Man X | `mstan/MegaManXSNESRecomp` | `v2.4.19` (`fe7dc88e64e8cb5f98d3e069efd9698d0255f745`) | `MegaManXSNESRecomp` | `mmx.sfc` — USA Rev 1, LoROM, CRC32 `DED53C64`, SHA-256 `b8f70a6e7fb93819f79693578887e2c11e196bdf1ac6ddc7cb924b1ad0be2d32` |
| Mega Man X2 | `mstan/MegaManX2Recomp` | `v0.2.4` (`2f284a391ed7b47144faf8c3b6ed38ab437ce520`) | `MegaManX2SNESRecomp` | `mmx2.sfc` — USA, LoROM + Cx4, 1,572,864 B, CRC32 `947B0355`, SHA-256 `f3246755f608a1e1dc9c848b61da3b824c7853b29b3be40df6fc7f2793a887ed` |
| Mega Man X3 | `mstan/MegamanX3SNESRecomp` | `v0.1.1` (`fbe4ea823801ab8889d5b739aa4cfc24514e3f0b`) | `MegaManX3SNESRecomp` | `mmx3.sfc` — USA, LoROM + Cx4, 2,097,152 B, CRC32 `FA0FE671`, SHA-256 `65b03268afac296330e8ff8d60dd0825879e13ed658b37713c034a3bd074f1d7` |

Pinned submodules in `MegaManXSNESRecomp` (`d12988c9`, v2.4.17; v2.4.19 has `snesrecomp` `60d8b0d8` and `recomp-ui` `78206efd`) `[V]`:
- `snesrecomp`: `af3c34538dcd59c0c690fac1a7f97945c1d7915a`
- `recomp-ui`: `5faf8cddbc67d370453f8783d52b4cd438c08dd4`
- `snesrecomp/lib/recomp-net`: `7a4d330ecf995b881d167234da3c0b01675fd512`
- `snesrecomp/lib/retcomm-rbengine`: `2a03e73693acee0fb78076ea058642c931bef12e`

Upstream ships prebuilt releases for Windows (`x64`) and Linux (`x64`), **not macOS** `[V]`.

## macOS Apple Silicon Build Probe (`[V]`)

Tested on Apple Silicon (macOS 26, AppleClang 21, `CMAKE_IGNORE_PREFIX_PATH="/opt/homebrew;/usr/local"`):

1. **Rust analyzer (`snesrecomp/recompiler-rs`)** `[V]`:
   - `snesrecomp/tools/v2_emit.py` retired the Python analyzer; the native Rust analyzer (`snesrecomp-analyze`) is required `[K]`.
   - Depends only on `serde_json = "1"`. Built cleanly in release mode on arm64 in **6.7 seconds** `[V]`.
2. **CMake + Ninja + Static SDL3 3.4.10** `[V]`:
   - `snesrecomp` fetches and builds **SDL3 3.4.10 as a static library** (`SDL_STATIC=ON`, `SDL_SHARED=OFF`) with Cocoa, Metal, CoreAudio, and HIDAPI/IOKit/MFi enabled, linking only macOS SDK frameworks and `libz.tbd` — zero Homebrew runtime dependencies `[V]`.
   - `libjuice-static`, `recomp-net`, `recomp-mod-core`, `recomp-persistence-core`, `recomp-input-core`, `recomp-diagnostics-core`, `recomp-ui`, and `MegaManXSNESRecomp` C/C++ sources all compiled cleanly on arm64 `[V]`.
3. **Python + Pillow (`build-requirements.txt`)** `[V]`:
   - `MegaManXSNESRecomp` requires `Pillow==12.3.0` at build time to convert the licensed Saber Zero sprite PNGs into `cache/mmx-source/saber-v1.bin` and `ride-zero-v1.bin` `[V]`.
   - `snesrecomp/tools/build_game.py` automatically creates a locked venv in `<cache>/python/<hash>` from `build-requirements.txt` `[K]`.
   - **Important**: macOS Command Line Tools ships Python 3.9.6, while `Pillow==12.3.0` requires Python 3.10+. `BuildTools` should download a pinned `python-build-standalone` arm64 archive into `<buildRoot>/Tools/` (SHA-256 verified) so end-users never need Homebrew Python `[K]`.
4. **Full ROM-backed generation & headless smoke test** `[U]`:
   - Needs a real verified `Mega Man X (USA) (Rev 1)` ROM to test end-to-end `build_game.py --profile release --purpose player`, verify `otool -L` has no Homebrew links, and confirm launching with `SkipLauncher = 1` vs `SkipLauncher = 0`.

## Shared Donor ROMs (X2 & X3 inside X1 Mods)

`MegaManXSNESRecomp` ships 18 preloaded mod packages under `mods/preloaded/packages/` `[V]`, including:
- `megaman-x.character.zero` (Playable Zero: X1 Zero, X3 Behavior, Modern Zero, Saber Zero)
- `megaman-x.character.saber-zero` (Saber Zero settings)
- `megaman-x.coop` & `megaman-x.coop.learner` (X / Zero co-op, local & netplay)
- `megaman-x.weapons.x2` (8 X2 boss weapons) & `megaman-x.weapons.x3` (8 X3 boss weapons)
- `megaman-x.armor` (X2 / X3 donor armor)
- `megaman-x.enhancement.widescreen`, `megaman-x.enhancement.password-save`, `megaman-x.enhancement.msu1`
- `megaman-x.mode.boss-rush`, `megaman-x.gameplay.damage-dealt`, `megaman-x.gameplay.damage-received`, accessibility & developer mods

How donor ROMs work `[K]` (`docs/mod-source-roms.md`):
- X3 Zero, Modern Zero, Saber Zero, Co-op, X3 Weapons, and X3 Armor share `shared_key = "megaman-x.source.x3"`.
- X2 Weapons and X2 Armor share `shared_key = "megaman-x.source.x2"`.
- Mod state stores each path as `[[shared_resource]]` with `id` and `path` (not `key`) `[V]` (`mod_runtime.cpp`, `save_state`).
- Both accept plain `.sfc`/`.smc` with or without a 512-byte copier header (stripped before SHA-256 verification).
- At activation, `src/mmx_source_assets.cpp` extracts private caches into `cache/mmx-source/` beside the executable — no developer caches or ROM bytes are ever distributed.
- **Architectural win**: Storing `RomSource` records keyed by `Game` (`.x1`, `.x2`, `.x3`) from day one lets X1 mods immediately use the player's verified X2/X3 ROMs in M1, and lets M2 unlock building and playing X2 and X3 with zero data model migration.

## Config, Saves & Isolation

- **Config**: `config.ini` beside the executable (`[General]`, `[Graphics]`, `[Sound]`, `[KeyMap]`, `[GamepadMap]`). `SkipLauncher = 1` boots straight into the game; `Ctrl+L` or `Select+L3` reopens the built-in `recomp-ui` overlay mid-game for mods/netplay `[K]`.
- **Password saves**: `mmx-password.srm` (and `mmx-password.srm.bak`) beside the executable via `megaman-x.enhancement.password-save` (enabled by default). Save states live in `saves/` beside the executable `[K]`.
- **Per-profile isolation**: Each profile owns `<DataFolder>/Profiles/<uuid>/game/` containing its built executable, staged `mods/preloaded/`, `config.ini`, `mmx-password.srm`, `saves/`, `cache/`, and `logs/`.
- **ROM handling**: Never copy, ship, or upload any ROM. Plain `.sfc`/`.smc` is passed in place; `.zip`/`.7z` or headered ROMs (if needed) use `LauncherKit.TemporaryROM` (private mode-700 folder cleaned on exit and next launch).

## Licensing

- `MegaManXSNESRecomp`, `MegaManX2Recomp`, `MegamanX3SNESRecomp`, and `snesrecomp` are licensed under **PolyForm Noncommercial 1.0.0** (with `PERMISSIONS.md`).
- `MMXLauncherPlus` itself stays free and open source (MIT), credits `mstan`, `RetroPortingToolKit`, `RaphaelAzev` (Saber Zero), and `Project Zero` contributors, and never bundles ROMs, generated C, or copyrighted Capcom assets.

## PlayStation ports: X4, X5, X6 (`psxrecomp`, 2026-12-19)

| Game | Repo and tested commit | Disc (USA, one MODE2/2352 track) | SHA-256 of the raw track |
| --- | --- | --- | --- |
| Mega Man X4 | `mstan/MegaManX4Recomp` `ea644c01` | SLUS-00561, 592,217,136 B, CRC32 `84774766` | `3ceab06ac99add4035f912188bcbf5b16c02056f46a33d38ff0c8dbce6cb613b` |
| Mega Man X5 | `mstan/MegaManX5Recomp` `f87c389d` | SLUS-01334, 582,954,960 B, CRC32 `0D0CE609` | `be731bc4b9d3211b9267a34b8a68c769199a15479b14004ff25b67cdfebe8af4` |
| Mega Man X6 v1.1 | `mstan/MegaManX6Recomp` `f886618d` (not built yet) | SLUS-01395, 599,985,792 B, CRC32 `8E6D014D` | `91ef53c12c3a3eb3362d51d524d3f83cd4ff8e68bf2d2ad6c5c8ea4e0310d318` |

All three pin `psxrecomp` `3f4d99db` and `recomp-ui` `41db92da` `[V]`. X6 v1.0 (`62a6eb0d…`, CRC32 `031BE0E9`) has the same
serial and size, and isn't supported.

- X4 and X5 build and run on Apple silicon from the launcher, about two minutes each, linking only system libraries `[V]`.
- `psxrecomp_cli.py generate` refuses a CHD ("unsupported kind cue"), so the launcher extracts the boot program itself `[V]`.
- The bundled fmt 9 fails to compile with Apple clang 21 unless `FMT_CONSTEVAL` is defined empty `[V]`.
- X5's co-op mod is on by default and draws two pictures side by side; turned off in new profiles `[V]`.
- Licenses: X4 MIT; X5, X6, and `psxrecomp` PolyForm Noncommercial 1.0.0 `[V]`.
- Not checked yet: X6 at all, and a full playthrough of X4 and X5 `[U]`.
