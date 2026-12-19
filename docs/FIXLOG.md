# Fix log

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
