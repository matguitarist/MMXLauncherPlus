# MMX Launcher Plus

> [Version française](README.fr.md)

A native Apple silicon Mac launcher that builds [`mstan`](https://github.com/mstan)’s static recompilations of *Mega Man X*, *X2*, and *X3* (Super Nintendo, `snesrecomp`) and *Mega Man X4*, *X5*, and *X6* (PlayStation, `psxrecomp`) on your own Mac from your own ROMs and discs, keeping saves, settings, and mods isolated across profiles.

**[Download MMX Launcher Plus](https://github.com/matguitarist/MMXLauncherPlus/releases/latest/download/MMXLauncherPlus.dmg)** · macOS 26 or later, Apple silicon.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/play-dark.webp">
  <img src="docs/screenshots/play-light.webp" alt="MMX Launcher Plus Play page for Mega Man X with donor ROM status">
</picture>

## What it does

- **Verifies your ROMs in place** (`.sfc`, `.smc`, `.zip`, or `.7z`) for *Mega Man X* (USA Rev 1), *Mega Man X2* (USA), and *Mega Man X3* (USA) without copying or uploading them.
- **Takes your PlayStation discs** as `.chd`, `.cue` with its `.bin`, or `.bin`: *Mega Man X4* (USA), *Mega Man X5* (USA), and *Mega Man X6* (USA, v1.1). A CHD is unpacked once into the data folder, about 600 MB, so the game starts quickly. No BIOS needed. X6 hasn’t been tested on a Mac yet.
- **Builds natively on Apple silicon** from pinned upstream commits using Apple’s Command Line Tools and isolated build tools (no Homebrew required).
- **Updates the games**: says when a port has a new release on GitHub, shows what changed, and rebuilds your profile with it in one click, keeping saves, settings, and mods.
- **Profiles & saves**: keep separate profiles per game with isolated `config.ini`, `mmx-password.srm`, save states, and automatic save backups.
- **Donor ROMs for X1 mods**: verified X2 and X3 ROMs wire into X1’s Zero, Saber Zero, Co-op, and X2/X3 Weapons & Armor mods automatically.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/profiles-dark.webp">
  <img src="docs/screenshots/profiles-light.webp" alt="MMX Launcher Plus Profiles view">
</picture>

## Build from source

Requires macOS 26 on Apple silicon and Swift 6.2 (Xcode / Command Line Tools):

```zsh
./build.sh --open
```

Run tests and checks:

```zsh
swift test --scratch-path ~/Library/Developer/MMXLauncherPlus/test-build
tools/selftest.sh
tools/snap.sh
tools/grid-lint.sh
swift tools/check-layout.swift /tmp/MMXLauncherPlus-shots/*-layout.json
tools/l10n-check.sh
```

## Legal

MMX Launcher Plus ships **no ROMs, no game assets, and no recompiled game code**. You provide your own legally obtained ROMs and discs; each port is built locally on your Mac. Upstream `MegaManXSNESRecomp`, `MegaManX2Recomp`, `MegamanX3SNESRecomp`, `MegaManX5Recomp`, `MegaManX6Recomp`, `snesrecomp`, and `psxrecomp` are licensed under PolyForm Noncommercial 1.0.0; `MegaManX4Recomp` is MIT. CHD discs are read with [libchdr](https://github.com/rtissera/libchdr); its licenses are in [Vendor](Vendor/Third-Party%20Licenses.txt). Unofficial project, not affiliated with Capcom or the upstream authors.

## License

MIT — see [LICENSE](LICENSE).
