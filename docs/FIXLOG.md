# Fix log

## 2026-12-24 The build could install an app with a broken signature

Symptom: `./build.sh` said "installed … (signed: …)", but the app's signature didn't verify.
Cause: the script took the first certificate listed, which can be listed and still not sign, and hid codesign's failure with `|| true`.
Fix: `build.sh` tries each certificate on a small file and uses the first that signs, stops when compiling, signing or verifying fails, and replaces the installed app only after that.
Rule: Never hide a signing failure. Verify the finished app before it replaces the one that works.

## 2026-12-19 X1 mods asked for the X2 or X3 ROM although both were verified

Symptom: With X2 / X3 Armor on, the game said "Select your Mega Man X2 USA ROM for the selected armor" and quit. X2 and X3 Weapons, X3 Zero and Saber Zero couldn't get their ROM either.
Cause: `ModState` wrote `[[shared_resource]]` entries with `key = "megaman-x.source.x2"`; snesrecomp reads and writes `id`, so it skipped them. The tests read the file back with our own parser, which made the same mistake. `ModCatalog` also looked for the armor choice in an option named `donor` (it is `game`) and used wrong feature ids for the weapons in its built-in list.
Fix: `ModState` writes `id`, and turns an old `key` into `id` at the next Play. `ModCatalog` uses the names in the game's manifests. The live self-test (`MMX_X2_ROM_PATH` and `MMX_X3_ROM_PATH` beside `MMX_X1_ROM_PATH`, with `APP_SELFTEST_BUILD=1`) starts the real game with armor and weapons on and checks that it took the ROMs.
Rule: Test a file another program reads against text that program wrote, and once against the program itself; a round trip through our own code proves nothing.

## 2026-12-19 Try Again after a failed rebuild made a second profile

Symptom: When rebuilding a profile failed, Try Again built the game into a new profile ("Mega Man X 2") and left the old one as it was.
Cause: `retryInstall()` kept only the game of the failed build, not the profile being rebuilt.
Fix: `InstallState` keeps `target` and `update`, and `retryInstall()` starts the same build again; if the profile was deleted meanwhile, it builds nothing.
Rule: A retry starts from everything the first attempt was given, not from what can be worked out again.

## 2026-12-14 Mega Man X3 build fails looking for `snesrecomp-analyze`

Symptom: Building Mega Man X3 failed during ROM analysis with `RuntimeError: Cargo succeeded but did not create .../snesrecomp/recompiler-rs/target/release/snesrecomp-analyze`.
Cause: `snesrecomp/tools/build_game.py` sets `CARGO_TARGET_DIR=<cache>/recompiler-target` so Cargo writes the compiled binary there, but X3's older pinned `snesrecomp` commit (`635c5581`) hardcodes `CRATE / "target" / "release" / "snesrecomp-analyze"` in `build_native_analyzer.py` and `v2_analyze.py` instead of honoring `CARGO_TARGET_DIR`.
Fix: Added `GameBuilder.linkAnalyzerTargetDirectory(sourceDir:cacheDir:)` and called it in `GameBuilder.build(...)` before invoking `build_game.py`, symlinking `snesrecomp/recompiler-rs/target` to `<cacheDir>/recompiler-target`.
Rule: When invoking a build driver that redirects `CARGO_TARGET_DIR` into a shared cache, verify that all helper scripts in pinned older submodules honor `CARGO_TARGET_DIR` (or link `<crate>/target` to that cache directory) so compiled Rust tools are found at both paths.
