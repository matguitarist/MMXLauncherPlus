import Foundation
import ProcessKit

/// Building a PlayStation port: `psxrecomp` turns the disc's program into C, then CMake and Ninja compile it with the
/// engine. The free OpenBIOS is built in, so no BIOS dump is needed. Everything made from the disc is deleted afterwards.
extension GameBuilder {
    /// `disc` is a .cue or .bin (an unpacked one for a CHD), already verified.
    func buildDisc(_ disc: URL, cancel: Shell.CancelFlag?, progress: Progress) async throws -> BuiltGame {
        let fm = FileManager.default
        guard fm.fileExists(atPath: disc.path) else { throw Failure.romMissing }
        let game = recipe.game
        let runID = UUID().uuidString
        let work = buildRoot.appending(path: "Work/\(game.rawValue)-\(runID)", directoryHint: .isDirectory)
        let staging = buildRoot.appending(path: "Staged/\(game.rawValue)-\(runID)", directoryHint: .isDirectory)
        // The ports' game.toml fixes both places, inside the sources: the program, and the C made from it.
        let program = sourceDirectory.appending(path: "mm\(game.rawValue)/\(game.bootFile ?? "")")
        let generated = sourceDirectory.appending(path: "build", directoryHint: .isDirectory)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: work)
            try? fm.removeItem(at: program)
            try? fm.removeItem(at: generated)
        }

        progress.step(.sources)
        try await prepareSources(cancel: cancel, log: progress.line)

        progress.step(.generate)
        do {
            let data = try DiscCheck.bootProgram(of: disc, game: game)
            try fm.createDirectory(at: program.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: program)
        } catch {
            throw Failure.romExtractionFailed("\(error)")
        }
        let emitter = work.appending(path: "recompiler", directoryHint: .isDirectory)
        let engine = sourceDirectory.appending(path: "psxrecomp/recompiler", directoryHint: .isDirectory)
        try await run(tools.cmake, ["-S", engine.path, "-B", emitter.path] + cmakeArguments, .generate, cancel, progress)
        try await run(tools.cmake, ["--build", emitter.path, "--target", "psxrecomp-game", "--parallel", "\(jobs)"], .generate, cancel, progress)
        try await run(emitter.appending(path: "psxrecomp-game"), ["--config", "game.toml"], .generate, cancel, progress)

        progress.step(.compile)
        let build = work.appending(path: "game", directoryHint: .isDirectory)
        let arguments = ["-S", sourceDirectory.path, "-B", build.path] + cmakeArguments + Self.discDefinitions(for: recipe)
        try await run(tools.cmake, arguments, .compile, cancel, progress)
        try await run(tools.cmake, ["--build", build.path, "--target", "psx-runtime", "--parallel", "\(jobs)"], .compile, cancel, progress)

        progress.step(.check)
        let binary = build.appending(path: recipe.executable)
        guard fm.isExecutableFile(atPath: binary.path) else { throw Failure.missingExecutable(recipe.executable) }
        try Self.checkLinks(binary: binary)
        try Self.checkArchitecture(binary: binary)
        do {
            let built = try Self.stageDiscGame(recipe: recipe, sources: sourceDirectory, build: build, into: staging)
            removeOtherSources()
            return built
        } catch {
            try? fm.removeItem(at: staging)
            throw Failure.stagingFailed(error.localizedDescription)
        }
    }

    private var cmakeArguments: [String] {
        BuildTools.cmakeBaseArguments(ninja: tools.ninja) + ["-DPython3_EXECUTABLE=\(tools.python.path)"]
    }

    /// What upstream's own releases are built with (docs/RELEASING_A_TITLE.md and each port's packaging/release.toml).
    static func discDefinitions(for recipe: BuildRecipe) -> [String] {
        let common = [
            // The fmt 9 the engine carries doesn't compile with Xcode 26's clang without this, as its recompiler/ already does.
            "-DCMAKE_CXX_FLAGS=-DFMT_CONSTEVAL=",
            "-DPSX_RELEASE_CHANNEL=public",
            "-DPSXRECOMP_BIOS_STEMS=OpenBIOS",
            "-DPSX_DEBUG_TOOLS=OFF",
            "-DPSX_RECOMP_UI=ON",
            "-DPSX_ENABLE_VULKAN=OFF",
        ]
        return switch recipe.game {
        case .x4: common + ["-DPSX_PGXP_VARIANT=OFF", "-DPSX_NETPLAY=ON"]
        case .x5: common + ["-DPSX_PGXP_VARIANT=OFF", "-DPSX_NETPLAY=ON", "-DPSX_GL_BATCH_IMPL=HLE"]
        case .x6: common + ["-DPSX_NATIVE_KERNEL=OFF", "-DMMX6_ENABLE_LOOPBACK_HOST_LAB=OFF", "-DMMX6_ENABLE_PORTABLE_CPU_HOST_LAB=OFF", "-DBUILD_TESTING=OFF"]
        case .x1, .x2, .x3: []
        }
    }

    private func run(_ tool: URL, _ arguments: [String], _ step: Step, _ cancel: Shell.CancelFlag?, _ progress: Progress) async throws {
        if cancel?.isCancelled == true { throw CancellationError() }
        let result = try await Shell.run(tool.path, arguments, options: Shell.Options(
            directory: sourceDirectory,
            environment: ["PATH": tools.pathEnvironment],
            stdout: .capture,
            stderr: .merged,
            timeout: .seconds(1800),
            cancel: cancel,
            onLine: { line in
                if step == .compile, let (done, total) = Self.parseNinjaProgress(line) { progress.compiled(done, total) }
                progress.line(line)
            }
        ))
        if result.cancelled { throw CancellationError() }
        guard result.succeeded else { throw Failure.buildFailed(step, result.text) }
    }

    /// The executable and what it reads beside it: the BIOS, the menu's pictures, the mods and the release settings.
    static func stageDiscGame(recipe: BuildRecipe, sources: URL, build: URL, into staging: URL) throws -> BuiltGame {
        let fm = FileManager.default
        try? fm.removeItem(at: staging)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        for name in [recipe.executable, "bios", "assets", "mods"] {
            try fm.copyItem(at: build.appending(path: name), to: staging.appending(path: name))
        }
        for name in ["game.toml", "input.ini"] {
            try fm.copyItem(at: sources.appending(path: "packaging/release/\(name)"), to: staging.appending(path: name))
        }
        // One player would see two pictures side by side: X5 starts with split-screen co-op on. Its menu turns it on.
        if recipe.game == .x5 {
            let state = """
            format_version = 2

            [[feature]]
            package_id = "mmx5.coop"
            id = "coop"
            enabled = false

            """
            try Data(state.utf8).write(to: staging.appending(path: "mods/state.toml"))
        }
        return BuiltGame(recipe: recipe, root: staging, executable: staging.appending(path: recipe.executable))
    }
}
