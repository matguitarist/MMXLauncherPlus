import ArchiveKit
import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("GameBuilder")
struct GameBuilderTests {
    @Test("BuildRecipe.current returns pinned recipes for X1, X2, and X3")
    func currentRecipes() throws {
        let x1 = try #require(BuildRecipe.current(for: .x1))
        #expect(x1.version == "2026.12.19.1")
        #expect(x1.release == "v2.4.19")
        #expect(x1.game == .x1)
        #expect(x1.repoURL == "https://github.com/mstan/MegaManXSNESRecomp.git")
        #expect(x1.commit == "fe7dc88e64e8cb5f98d3e069efd9698d0255f745")
        #expect(x1.snesrecompCommit == "60d8b0d816c3218528d26f62613ddcc0acc99732")
        #expect(x1.recompUICommit == "78206efd99cda2f9e1345377c4e5421dfdc61906")
        #expect(x1.executable == "MegaManXSNESRecomp")

        let x2 = try #require(BuildRecipe.current(for: .x2))
        #expect(x2.game == .x2)
        #expect(x2.repoURL == "https://github.com/mstan/MegaManX2Recomp.git")
        #expect(x2.commit == "2f284a391ed7b47144faf8c3b6ed38ab437ce520")
        #expect(x2.snesrecompCommit == "72cecbd6fd27aeaed5e37686eeff3e81044f8e0f")
        #expect(x2.executable == "MegaManX2SNESRecomp")

        let x3 = try #require(BuildRecipe.current(for: .x3))
        #expect(x3.game == .x3)
        #expect(x3.repoURL == "https://github.com/mstan/MegamanX3SNESRecomp.git")
        #expect(x3.commit == "fbe4ea823801ab8889d5b739aa4cfc24514e3f0b")
        #expect(x3.snesrecompCommit == "635c5581204c82a959c193128c61ab6024c59338")
        #expect(x3.executable == "MegaManX3SNESRecomp")
    }

    @Test("checkLinks accepts macOS system libraries and rejects /opt/homebrew and /usr/local")
    func checkLinksValidation() throws {
        let validOtool = """
        /tmp/MegaManXSNESRecomp:
        \t/usr/lib/libz.1.dylib (compatibility version 1.0.0, current version 1.2.12)
        \t/System/Library/Frameworks/Cocoa.framework/Versions/A/Cocoa (compatibility version 1.0.0, current version 24.0.0)
        \t/System/Library/Frameworks/Metal.framework/Versions/A/Metal (compatibility version 1.0.0, current version 367.2.0)
        \t/System/Library/Frameworks/CoreAudio.framework/Versions/A/CoreAudio (compatibility version 1.0.0, current version 1.0.0)
        \t/usr/lib/libc++.1.dylib (compatibility version 1.0.0, current version 1800.101.0)
        \t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1351.0.0)
        """
        try GameBuilder.checkLinks(otoolOutput: validOtool)
        #expect(GameBuilder.disallowedLinks(in: validOtool).isEmpty)

        let homebrewOtool = """
        /tmp/MegaManXSNESRecomp:
        \t/usr/lib/libz.1.dylib (compatibility version 1.0.0, current version 1.2.12)
        \t/opt/homebrew/opt/sdl3/lib/libSDL3.0.dylib (compatibility version 1.0.0, current version 1.0.0)
        """
        #expect(throws: GameBuilder.Failure.disallowedLinks(["/opt/homebrew/opt/sdl3/lib/libSDL3.0.dylib"])) {
            try GameBuilder.checkLinks(otoolOutput: homebrewOtool)
        }

        let usrLocalOtool = """
        /tmp/MegaManXSNESRecomp:
        \t/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation (compatibility version 300.0.0, current version 3330.0.0)
        \t/usr/local/lib/libfoo.dylib (compatibility version 1.0.0, current version 1.0.0)
        """
        #expect(throws: GameBuilder.Failure.disallowedLinks(["/usr/local/lib/libfoo.dylib"])) {
            try GameBuilder.checkLinks(otoolOutput: usrLocalOtool)
        }
    }

    @Test("buildGameArguments passes isolated release flags, cache, and arm64 CMake defines")
    func buildArgumentsConstruction() {
        let sourceDir = URL(fileURLWithPath: "/tmp/mmx/Sources/x1-2026.12.12.1", isDirectory: true)
        let romPath = URL(fileURLWithPath: "/tmp/mmx/RunROM/mmx.sfc")
        let buildDir = URL(fileURLWithPath: "/tmp/mmx/Work/x1-build", isDirectory: true)
        let cacheDir = URL(fileURLWithPath: "/tmp/mmx/Cache/snesrecomp", isDirectory: true)
        let cmake = URL(fileURLWithPath: "/tmp/mmx/Tools/cmake-4.5.1/CMake.app/Contents/bin/cmake")

        let args = GameBuilder.buildGameArguments(
            sourceDir: sourceDir,
            romPath: romPath,
            buildDir: buildDir,
            cacheDir: cacheDir,
            cmake: cmake,
            jobs: 8
        )

        #expect(args.first == sourceDir.appending(path: "snesrecomp/tools/build_game.py").path)
        #expect(args.contains("--title"))
        #expect(args.contains(sourceDir.path))
        #expect(args.contains("--rom"))
        #expect(args.contains(romPath.path))
        #expect(args.contains("--build-dir"))
        #expect(args.contains(buildDir.path))
        #expect(args.contains("--cache"))
        #expect(args.contains(cacheDir.path))
        #expect(args.contains("--profile"))
        #expect(args.contains("release"))
        #expect(args.contains("--cmake"))
        #expect(args.contains(cmake.path))
        #expect(args.contains("--jobs"))
        #expect(args.contains("8"))
        #expect(args.contains("--define=-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"))
        #expect(args.contains("--define=-DCMAKE_OSX_ARCHITECTURES=arm64"))
    }

    @Test("parseNinjaProgress parses [done/total] lines")
    func ninjaProgress() {
        let parsed = GameBuilder.parseNinjaProgress("[184/312] Building C object foo.c.o")
        #expect(parsed?.0 == 184)
        #expect(parsed?.1 == 312)
        #expect(GameBuilder.parseNinjaProgress("Configuring done") == nil)
        #expect(GameBuilder.parseNinjaProgress("[0/0] invalid") == nil)
    }

    @Test("prepareROM passes plain files in place and cleans up unpacked zip ROMs on discard")
    func temporaryROMCleanup() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "mmx-temprom-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let plainROM = root.appending(path: "mmx.sfc")
        let bytes = Data("MEGAMAN X TEST ROM".utf8)
        try bytes.write(to: plainROM)

        let inPlace = try await GameBuilder.prepareROM(
            GameBuilder.ROMInput(url: plainROM, kind: .file),
            root: root.appending(path: "RunROM", directoryHint: .isDirectory)
        )
        #expect(inPlace.url == plainROM)
        #expect(inPlace.folder == nil)
        inPlace.discard()
        #expect(fm.fileExists(atPath: plainROM.path))

        let zipURL = root.appending(path: "mmx.zip")
        _ = try await Zip.pack(files: [plainROM], to: zipURL)
        let runROM = root.appending(path: "RunROM", directoryHint: .isDirectory)
        let unpacked = try await GameBuilder.prepareROM(
            GameBuilder.ROMInput(url: zipURL, kind: .zip, member: "mmx.sfc"),
            root: runROM
        )
        #expect(unpacked.url != zipURL)
        #expect(unpacked.folder != nil)
        #expect(fm.fileExists(atPath: unpacked.url.path))
        if let folder = unpacked.folder {
            let perms = (try fm.attributesOfItem(atPath: folder.path)[.posixPermissions] as? NSNumber)?.intValue
            #expect(perms == 0o700)
            unpacked.discard()
            #expect(!fm.fileExists(atPath: folder.path))
        }
        #expect(!fm.fileExists(atPath: unpacked.url.path))
    }

    @Test("linkAnalyzerTargetDirectory links recompiler-rs/target to shared cache recompiler-target")
    func analyzerTargetSymlink() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "mmx-target-link-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let sourceDir = root.appending(path: "Sources/x3-2026.12.13.1", directoryHint: .isDirectory)
        let crateDir = sourceDir.appending(path: "snesrecomp/recompiler-rs", directoryHint: .isDirectory)
        let cacheDir = root.appending(path: "Cache/snesrecomp", directoryHint: .isDirectory)
        try fm.createDirectory(at: crateDir, withIntermediateDirectories: true)

        try GameBuilder.linkAnalyzerTargetDirectory(sourceDir: sourceDir, cacheDir: cacheDir)

        let expectedTarget = cacheDir.appending(path: "recompiler-target", directoryHint: .isDirectory)
        let targetLink = crateDir.appending(path: "target", directoryHint: .isDirectory)
        #expect(fm.fileExists(atPath: expectedTarget.path))
        let dest = try fm.destinationOfSymbolicLink(atPath: targetLink.path)
        #expect(dest == expectedTarget.path)

        // Writing a binary via CARGO_TARGET_DIR makes it visible at CRATE/target/release/snesrecomp-analyze.
        let releaseDir = expectedTarget.appending(path: "release", directoryHint: .isDirectory)
        try fm.createDirectory(at: releaseDir, withIntermediateDirectories: true)
        let binary = releaseDir.appending(path: "snesrecomp-analyze")
        try Data("#!/bin/sh\n".utf8).write(to: binary)
        let crateBinary = crateDir.appending(path: "target/release/snesrecomp-analyze")
        #expect(fm.fileExists(atPath: crateBinary.path))

        // Calling again is idempotent.
        try GameBuilder.linkAnalyzerTargetDirectory(sourceDir: sourceDir, cacheDir: cacheDir)
        #expect(try fm.destinationOfSymbolicLink(atPath: targetLink.path) == expectedTarget.path)
    }

    @Test("A finished build deletes the same game's other sources, never another game's")
    func removesOtherSources() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "mmx-sources-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? fm.removeItem(at: root) }
        let sources = root.appending(path: "Sources", directoryHint: .isDirectory)
        for name in [BuildRecipe.x1.folderName, "x1-2026.12.12.1", "x1-v2.4.18", "x2-2026.12.13.1"] {
            try fm.createDirectory(at: sources.appending(path: name), withIntermediateDirectories: true)
        }
        let tools = BuildTools.PreparedTools(cmake: root, ninja: root, python: root, cargo: root, toolsRoot: root)
        GameBuilder(recipe: .x1, buildRoot: root, tools: tools).removeOtherSources()
        #expect(try fm.contentsOfDirectory(atPath: sources.path).sorted() == [BuildRecipe.x1.folderName, "x2-2026.12.13.1"].sorted())
    }
}
