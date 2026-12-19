import ArchiveKit
import Foundation
import LauncherKit
import ProcessKit

/// Builds a native Apple Silicon executable for a pinned `snesrecomp` title from the player's ROM:
/// unpacks archived ROMs temporarily via `TemporaryROM`, fetches pinned upstream sources with submodules,
/// runs `snesrecomp/tools/build_game.py` in an isolated toolchain environment without Homebrew,
/// verifies `otool -L` links and `arm64` architecture, stages runtime files into `BuiltGame`,
/// and removes temporary ROMs and generated C build trees on exit.
public struct GameBuilder: Sendable {
    /// Stages reported while building a game.
    public enum Step: Int, CaseIterable, Sendable, Comparable {
        case sources
        case generate
        case compile
        case check

        public static func < (lhs: Step, rhs: Step) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// Typed failures raised during source checkout, generation, compilation, verification, or staging.
    public enum Failure: Error, Equatable, Sendable {
        case unsupportedGame(Game)
        case pathContainsSpace(String)
        case romMissing
        case romExtractionFailed(String)
        case fetchFailed(String)
        case wrongCommit(repo: String, expected: String, actual: String)
        case buildFailed(Step, String)
        case missingExecutable(String)
        case disallowedLinks([String])
        case wrongArchitecture(String)
        case stagingFailed(String)
    }

    /// Verified ROM location supplied to `GameBuilder`.
    public struct ROMInput: Equatable, Sendable {
        public var url: URL
        public var kind: ROMCheck.Kind
        public var member: String

        public init(url: URL, kind: ROMCheck.Kind, member: String = "") {
            self.url = url
            self.kind = kind
            self.member = member
        }
    }

    /// Cleanly staged output from a completed build, ready to install into a profile.
    public struct BuiltGame: Equatable, Sendable {
        public var recipe: BuildRecipe
        public var root: URL
        public var executable: URL
        public var modsPreloaded: URL?
        public var configINI: URL?
        public var assets: URL?
        public var mmxSourceCache: URL?

        public init(
            recipe: BuildRecipe,
            root: URL,
            executable: URL,
            modsPreloaded: URL? = nil,
            configINI: URL? = nil,
            assets: URL? = nil,
            mmxSourceCache: URL? = nil
        ) {
            self.recipe = recipe
            self.root = root
            self.executable = executable
            self.modsPreloaded = modsPreloaded
            self.configINI = configINI
            self.assets = assets
            self.mmxSourceCache = mmxSourceCache
        }

        /// Removes the temporary staging directory once its contents have been installed into a profile.
        public func discard() {
            try? FileManager.default.removeItem(at: root)
        }
    }

    /// Live callbacks invoked while building.
    public struct Progress: Sendable {
        public var step: @Sendable (Step) -> Void
        public var compiled: @Sendable (Int, Int) -> Void
        public var line: @Sendable (String) -> Void

        public init(
            step: @escaping @Sendable (Step) -> Void = { _ in },
            compiled: @escaping @Sendable (Int, Int) -> Void = { _, _ in },
            line: @escaping @Sendable (String) -> Void = { _ in }
        ) {
            self.step = step
            self.compiled = compiled
            self.line = line
        }
    }

    public var recipe: BuildRecipe
    public var buildRoot: URL
    public var tools: BuildTools.PreparedTools
    public var jobs: Int

    public init(
        recipe: BuildRecipe,
        buildRoot: URL,
        tools: BuildTools.PreparedTools,
        jobs: Int = max(2, ProcessInfo.processInfo.activeProcessorCount - 2)
    ) {
        self.recipe = recipe
        self.buildRoot = buildRoot
        self.tools = tools
        self.jobs = max(1, jobs)
    }

    /// Shared `snesrecomp` cache directory (`<buildRoot>/Cache/snesrecomp`).
    public var cacheDirectory: URL {
        buildRoot.appending(path: "Cache/snesrecomp", directoryHint: .isDirectory)
    }

    /// Pinned source checkout directory (`<buildRoot>/Sources/<game>-<version>`).
    public var sourceDirectory: URL {
        buildRoot.appending(path: "Sources/\(recipe.folderName)", directoryHint: .isDirectory)
    }

    /// Temporary ROM extraction root (`<buildRoot>/RunROM`).
    public var temporaryROMRoot: URL {
        buildRoot.appending(path: "RunROM", directoryHint: .isDirectory)
    }

    /// Runs a full isolated arm64 build for `recipe` using `rom`, returning a clean `BuiltGame` staging directory.
    ///
    /// Both any temporarily unpacked ROM and the CMake/generated C build tree are always removed before returning.
    public func build(
        rom: ROMInput,
        cancel: Shell.CancelFlag? = nil,
        progress: Progress = Progress()
    ) async throws -> BuiltGame {
        guard !buildRoot.path.contains(" ") else {
            throw Failure.pathContainsSpace(buildRoot.path)
        }
        if recipe.game.isDisc { return try await buildDisc(rom.url, cancel: cancel, progress: progress) }

        let fm = FileManager.default
        let runID = UUID().uuidString
        let buildDir = buildRoot.appending(path: "Work/\(recipe.game.rawValue)-\(runID)", directoryHint: .isDirectory)
        let stagingDir = buildRoot.appending(path: "Staged/\(recipe.game.rawValue)-\(runID)", directoryHint: .isDirectory)

        try fm.createDirectory(at: buildRoot, withIntermediateDirectories: true)
        try fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)

        // Always delete the generated C tree / CMake build directory when leaving build().
        defer { try? fm.removeItem(at: buildDir) }

        let tempROM = try await Self.prepareROM(rom, root: temporaryROMRoot)
        defer { tempROM.discard() }

        if cancel?.isCancelled == true { throw CancellationError() }

        // 1. Fetch/checkout pinned MegaManXSNESRecomp + submodules.
        progress.step(.sources)
        try await prepareSources(cancel: cancel, log: progress.line)

        if cancel?.isCancelled == true { throw CancellationError() }

        // 2. Run snesrecomp/tools/build_game.py (ROM analysis/emission -> CMake configure -> Ninja compile).
        progress.step(.generate)
        let script = sourceDirectory.appending(path: "snesrecomp/tools/build_game.py")
        guard fm.fileExists(atPath: script.path) else {
            throw Failure.fetchFailed("Missing snesrecomp/tools/build_game.py in \(sourceDirectory.path)")
        }

        try Self.linkAnalyzerTargetDirectory(sourceDir: sourceDirectory, cacheDir: cacheDirectory)

        let args = Self.buildGameArguments(
            sourceDir: sourceDirectory,
            romPath: tempROM.url,
            buildDir: buildDir,
            cacheDir: cacheDirectory,
            cmake: tools.cmake,
            jobs: jobs
        )
        let env = ["PATH": tools.pathEnvironment]

        let tracker = CompilePhaseTracker()
        let result = try await Shell.run(
            tools.python.path,
            args,
            options: Shell.Options(
                directory: sourceDirectory,
                environment: env,
                stdout: .capture,
                stderr: .merged,
                timeout: .seconds(1800),
                cancel: cancel,
                onLine: { line in
                    if tracker.markCompileIfStarted(line) {
                        progress.step(.compile)
                    }
                    if let (done, total) = Self.parseNinjaProgress(line) {
                        if tracker.markCompileIfStarted("[") {
                            progress.step(.compile)
                        }
                        progress.compiled(done, total)
                    }
                    progress.line(line)
                }
            )
        )
        if result.cancelled { throw CancellationError() }
        guard result.succeeded else {
            let step: Step = tracker.didEnterCompile ? .compile : .generate
            throw Failure.buildFailed(step, result.text)
        }

        // 3. Verify output binary, dynamic links, arm64 architecture, and stage clean BuiltGame tree.
        progress.step(.check)
        let builtBinary = buildDir.appending(path: recipe.executable)
        guard fm.isExecutableFile(atPath: builtBinary.path) else {
            throw Failure.missingExecutable(recipe.executable)
        }

        try Self.checkLinks(binary: builtBinary)
        try Self.checkArchitecture(binary: builtBinary)

        do {
            let built = try Self.stageBuiltGame(
                recipe: recipe,
                sourceDir: sourceDirectory,
                buildDir: buildDir,
                into: stagingDir
            )
            removeOtherSources()
            return built
        } catch let failure as Failure {
            try? fm.removeItem(at: stagingDir)
            throw failure
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw Failure.stagingFailed(error.localizedDescription)
        }
    }

    /// Deletes this game's sources for other versions, about 150 MB each, once a build succeeded.
    /// Building one of those versions again fetches them again.
    func removeOtherSources() {
        let fm = FileManager.default
        let folder = sourceDirectory.deletingLastPathComponent()
        for item in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? []
        where item.hasPrefix("\(recipe.game.rawValue)-") && item != recipe.folderName {
            try? fm.removeItem(at: folder.appending(path: item))
        }
    }

    // MARK: - Arguments & Parsing Helpers

    /// Ensures `snesrecomp/recompiler-rs/target` points at `<cacheDir>/recompiler-target`.
    ///
    /// `snesrecomp/tools/build_game.py` sets `CARGO_TARGET_DIR=<cacheDir>/recompiler-target`,
    /// but older pinned `snesrecomp` revisions (such as Mega Man X3's `635c5581`) still look
    /// for the compiled `snesrecomp-analyze` binary at `recompiler-rs/target/release/`.
    public static func linkAnalyzerTargetDirectory(sourceDir: URL, cacheDir: URL) throws {
        let fm = FileManager.default
        let crateDir = sourceDir.appending(path: "snesrecomp/recompiler-rs", directoryHint: .isDirectory)
        guard fm.fileExists(atPath: crateDir.path) else { return }

        let targetCache = cacheDir.appending(path: "recompiler-target", directoryHint: .isDirectory)
        try fm.createDirectory(at: targetCache, withIntermediateDirectories: true)

        let targetLink = crateDir.appending(path: "target", directoryHint: .isDirectory)
        if let existingDest = try? fm.destinationOfSymbolicLink(atPath: targetLink.path) {
            if existingDest == targetCache.path { return }
            try fm.removeItem(at: targetLink)
        } else if fm.fileExists(atPath: targetLink.path) {
            // Leave an existing non-symlink directory alone unless it is empty.
            let contents = (try? fm.contentsOfDirectory(atPath: targetLink.path)) ?? []
            guard contents.isEmpty else { return }
            try fm.removeItem(at: targetLink)
        }
        try fm.createSymbolicLink(atPath: targetLink.path, withDestinationPath: targetCache.path)
    }

    /// Builds the CLI arguments passed to `snesrecomp/tools/build_game.py`.
    public static func buildGameArguments(
        sourceDir: URL,
        romPath: URL,
        buildDir: URL,
        cacheDir: URL,
        cmake: URL,
        jobs: Int
    ) -> [String] {
        [
            sourceDir.appending(path: "snesrecomp/tools/build_game.py").path,
            "--title", sourceDir.path,
            "--rom", romPath.path,
            "--build-dir", buildDir.path,
            "--cache", cacheDir.path,
            "--profile", "release",
            "--engine-path", "hle",
            "--cmake", cmake.path,
            "--jobs", "\(max(1, jobs))",
            "--define=-DSNESRECOMP_GAMEPLAY_CONTROL=OFF",
            "--define=-DSNESRECOMP_PRIVATE_REVIEW=OFF",
            "--define=-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local",
            "--define=-DCMAKE_OSX_ARCHITECTURES=arm64",
            "--define=-DCMAKE_OSX_DEPLOYMENT_TARGET=\(BuildTools.deploymentTarget)",
        ]
    }

    /// Parses Ninja's `[done/total]` status prefix from a build output line.
    public static func parseNinjaProgress(_ line: String) -> (Int, Int)? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("["), let close = trimmed.firstIndex(of: "]") else { return nil }
        let inside = trimmed[trimmed.index(after: trimmed.startIndex)..<close]
        let parts = inside.split(separator: "/")
        guard parts.count == 2,
              let done = Int(parts[0]),
              let total = Int(parts[1]),
              total > 0
        else { return nil }
        return (done, total)
    }

    // MARK: - Link & Architecture Checks

    /// Runs `/usr/bin/otool -L` on `binary` and throws `Failure.disallowedLinks` if any dependency
    /// originates from `/opt/homebrew`, `/usr/local`, or any non-system/non-bundle location.
    public static func checkLinks(binary: URL) throws {
        let output = try Shell.runSync(
            "/usr/bin/otool",
            ["-L", binary.path],
            options: Shell.Options(timeout: .seconds(20))
        )
        guard output.succeeded else {
            throw Failure.buildFailed(.check, output.text)
        }
        try checkLinks(otoolOutput: output.text)
    }

    /// Validates captured `otool -L` output, throwing `Failure.disallowedLinks` when any linked
    /// library path points to `/opt/homebrew`, `/usr/local`, or another non-system prefix.
    public static func checkLinks(otoolOutput: String) throws {
        let bad = disallowedLinks(in: otoolOutput)
        if !bad.isEmpty {
            throw Failure.disallowedLinks(bad)
        }
    }

    /// Returns any disallowed dynamic library paths found in `otool -L` output.
    public static func disallowedLinks(in otoolOutput: String) -> [String] {
        let lines = otoolOutput
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        // First line of `otool -L <binary>` is `<binary>:` (ends with `:`).
        let entries = lines.first?.hasSuffix(":") == true ? Array(lines.dropFirst()) : lines

        var bad: [String] = []
        for entry in entries {
            guard let path = entry.split(separator: " ", maxSplits: 1).first.map(String.init),
                  !path.isEmpty
            else { continue }

            if path.hasPrefix("/opt/homebrew") || path.hasPrefix("/usr/local") {
                bad.append(path)
                continue
            }
            if path.hasPrefix("/System/Library/")
                || path.hasPrefix("/usr/lib/")
                || path.hasPrefix("@rpath/")
                || path.hasPrefix("@executable_path/")
                || path.hasPrefix("@loader_path/")
            {
                continue
            }
            bad.append(path)
        }
        return bad
    }

    /// Verifies via `/usr/bin/lipo -archs` that `binary` targets `arm64`.
    public static func checkArchitecture(binary: URL) throws {
        let output = try Shell.runSync(
            "/usr/bin/lipo",
            ["-archs", binary.path],
            options: Shell.Options(timeout: .seconds(20))
        )
        guard output.succeeded else {
            throw Failure.buildFailed(.check, output.text)
        }
        let archs = output.text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard archs.contains("arm64") else {
            throw Failure.wrongArchitecture(output.text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    // MARK: - Temporary ROM Handling

    /// Prepares a ROM for building: plain `.sfc`/`.smc` is passed in place; `.zip`/`.7z` is unpacked
    /// into a private mode-700 folder via `TemporaryROM` so the caller can remove it in `defer`.
    public static func prepareROM(_ input: ROMInput, root: URL) async throws -> TemporaryROM {
        let fm = FileManager.default
        guard fm.fileExists(atPath: input.url.path) else {
            throw Failure.romMissing
        }

        switch input.kind {
        case .file, .cue, .bin, .chd:
            return TemporaryROM.inPlace(input.url)

        case .zip, .sevenZip:
            let member = try await resolveArchiveMember(input)
            let bytes: Data
            do {
                bytes = switch input.kind {
                case .file, .cue, .bin, .chd: Data()
                case .zip: try await Zip.read(member, from: input.url, limit: ROMCheck.maxBytes)
                case .sevenZip: try await AnyArchive.read(member, from: input.url, limit: ROMCheck.maxBytes)
                }
            } catch {
                throw Failure.romExtractionFailed(error.localizedDescription)
            }
            let fileName = (member as NSString).lastPathComponent
            do {
                return try TemporaryROM.write(bytes, name: fileName, root: root)
            } catch {
                throw Failure.romExtractionFailed(error.localizedDescription)
            }
        }
    }

    private static func resolveArchiveMember(_ input: ROMInput) async throws -> String {
        if !input.member.isEmpty {
            return input.member
        }
        let entries: [String]
        do {
            entries = switch input.kind {
            case .file, .cue, .bin, .chd: []
            case .zip: try Zip.names(input.url)
            case .sevenZip: try await AnyArchive.names(input.url)
            }
        } catch {
            throw Failure.romExtractionFailed(error.localizedDescription)
        }
        let romEntries = entries.filter { entry in
            guard !entry.hasSuffix("/"), !entry.hasPrefix("__MACOSX/") else { return false }
            let ext = (entry as NSString).pathExtension.lowercased()
            return ROMCheck.romExtensions.contains(ext)
        }
        guard romEntries.count == 1 else {
            throw Failure.romExtractionFailed("Archive must contain a single .sfc or .smc ROM.")
        }
        return romEntries[0]
    }

    // MARK: - Source Checkout & Staging

    func prepareSources(cancel: Shell.CancelFlag?, log: @escaping @Sendable (String) -> Void) async throws {
        let fm = FileManager.default
        let gitPath = "/usr/bin/git"

        if fm.fileExists(atPath: sourceDirectory.appending(path: ".git").path) {
            if isCheckoutReady() {
                log("Using pinned \(recipe.game.repo) (\(recipe.shortCommit))")
                return
            }
            log("Updating \(recipe.game.repo) to \(recipe.shortCommit)…")
            let fetch = try await Shell.run(
                gitPath,
                ["-C", sourceDirectory.path, "fetch", "--tags", "origin"],
                options: Shell.Options(stdout: .capture, stderr: .merged, timeout: .seconds(180), cancel: cancel, onLine: log)
            )
            if fetch.cancelled { throw CancellationError() }
            if !fetch.succeeded {
                // If origin fetch failed, fall back to a clean clone below.
                try? fm.removeItem(at: sourceDirectory)
            }
        }

        if !fm.fileExists(atPath: sourceDirectory.appending(path: ".git").path) {
            try? fm.removeItem(at: sourceDirectory)
            try fm.createDirectory(at: sourceDirectory.deletingLastPathComponent(), withIntermediateDirectories: true)
            log("Cloning \(recipe.game.repo) (\(recipe.shortCommit))…")
            let clone = try await Shell.run(
                gitPath,
                ["clone", "--no-checkout", recipe.repoURL, sourceDirectory.path],
                options: Shell.Options(stdout: .capture, stderr: .merged, timeout: .seconds(300), cancel: cancel, onLine: log)
            )
            if clone.cancelled { throw CancellationError() }
            guard clone.succeeded else {
                throw Failure.fetchFailed(clone.text)
            }
        }

        let checkout = try await Shell.run(
            gitPath,
            ["-C", sourceDirectory.path, "checkout", "--force", recipe.commit],
            options: Shell.Options(stdout: .capture, stderr: .merged, timeout: .seconds(120), cancel: cancel, onLine: log)
        )
        if checkout.cancelled { throw CancellationError() }
        guard checkout.succeeded else {
            throw Failure.fetchFailed(checkout.text)
        }

        _ = try? await Shell.run(
            gitPath,
            ["-C", sourceDirectory.path, "submodule", "sync", "--recursive"],
            options: Shell.Options(stdout: .capture, stderr: .merged, timeout: .seconds(60), cancel: cancel)
        )

        log("Checking out submodules (\(recipe.game.engineFolder) & recomp-ui)…")
        var submodules = try await Shell.run(
            gitPath,
            ["-C", sourceDirectory.path, "submodule", "update", "--init", "--recursive", "--depth", "1"],
            options: Shell.Options(stdout: .capture, stderr: .merged, timeout: .seconds(300), cancel: cancel, onLine: log)
        )
        if submodules.cancelled { throw CancellationError() }
        if !submodules.succeeded {
            submodules = try await Shell.run(
                gitPath,
                ["-C", sourceDirectory.path, "submodule", "update", "--init", "--recursive"],
                options: Shell.Options(stdout: .capture, stderr: .merged, timeout: .seconds(300), cancel: cancel, onLine: log)
            )
            if submodules.cancelled { throw CancellationError() }
            guard submodules.succeeded else {
                throw Failure.fetchFailed(submodules.text)
            }
        }

        try verifyPinnedCommits()
    }

    private func isCheckoutReady() -> Bool {
        (try? verifyPinnedCommits()) != nil
    }

    private func verifyPinnedCommits() throws {
        try verifyHeadCommit(at: sourceDirectory, expected: recipe.commit, label: recipe.game.repo)
        for (name, pinned) in [(recipe.game.engineFolder, recipe.engineCommit), ("recomp-ui", recipe.recompUICommit)] {
            try verifyHeadCommit(
                at: sourceDirectory.appending(path: name, directoryHint: .isDirectory),
                expected: try pinned ?? recordedCommit(ofSubmodule: name),
                label: name
            )
        }
    }

    /// The commit the checked-out sources record for a submodule, for a release the launcher doesn't pin.
    private func recordedCommit(ofSubmodule name: String) throws -> String {
        let output = try Shell.runSync(
            "/usr/bin/git",
            ["-C", sourceDirectory.path, "rev-parse", "HEAD:\(name)"],
            options: Shell.Options(timeout: .seconds(20))
        )
        guard output.succeeded else { throw Failure.fetchFailed(output.text) }
        return output.text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func verifyHeadCommit(at directory: URL, expected: String, label: String) throws {
        let output = try Shell.runSync(
            "/usr/bin/git",
            ["-C", directory.path, "rev-parse", "HEAD"],
            options: Shell.Options(timeout: .seconds(20))
        )
        let actual = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard output.succeeded, actual.lowercased() == expected.lowercased() else {
            throw Failure.wrongCommit(repo: label, expected: expected, actual: actual)
        }
    }

    private static func stageBuiltGame(
        recipe: BuildRecipe,
        sourceDir: URL,
        buildDir: URL,
        into stagingDir: URL
    ) throws -> BuiltGame {
        let fm = FileManager.default
        try? fm.removeItem(at: stagingDir)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        // Executable
        let srcExec = buildDir.appending(path: recipe.executable)
        let dstExec = stagingDir.appending(path: recipe.executable)
        try fm.copyItem(at: srcExec, to: dstExec)

        // Preloaded mods catalog
        let modsBuild = buildDir.appending(path: "mods/preloaded", directoryHint: .isDirectory)
        let modsSource = sourceDir.appending(path: "mods/preloaded", directoryHint: .isDirectory)
        let modsOrigin = fm.fileExists(atPath: modsBuild.path) ? modsBuild : (fm.fileExists(atPath: modsSource.path) ? modsSource : nil)
        var stagedMods: URL?
        if let modsOrigin {
            let dstMods = stagingDir.appending(path: "mods/preloaded", directoryHint: .isDirectory)
            try fm.createDirectory(at: dstMods.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: modsOrigin, to: dstMods)
            stagedMods = dstMods
        }

        // Default config.ini
        let configBuild = buildDir.appending(path: "config.ini")
        let configSource = sourceDir.appending(path: "config.ini")
        let configOrigin = fm.fileExists(atPath: configBuild.path) ? configBuild : (fm.fileExists(atPath: configSource.path) ? configSource : nil)
        var stagedConfig: URL?
        if let configOrigin {
            let dstConfig = stagingDir.appending(path: "config.ini")
            try fm.copyItem(at: configOrigin, to: dstConfig)
            stagedConfig = dstConfig
        }

        // Runtime assets (recomp-ui fonts, boxart.tga, shaders)
        let assetsBuild = buildDir.appending(path: "assets", directoryHint: .isDirectory)
        var stagedAssets: URL?
        if fm.fileExists(atPath: assetsBuild.path) {
            let dstAssets = stagingDir.appending(path: "assets", directoryHint: .isDirectory)
            try fm.copyItem(at: assetsBuild, to: dstAssets)
            stagedAssets = dstAssets
        }

        // Build-time Saber Zero / Project Zero caches (if produced)
        let mmxCacheBuild = buildDir.appending(path: "cache/mmx-source", directoryHint: .isDirectory)
        var stagedCache: URL?
        if fm.fileExists(atPath: mmxCacheBuild.path) {
            let dstCache = stagingDir.appending(path: "cache/mmx-source", directoryHint: .isDirectory)
            try fm.createDirectory(at: dstCache.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: mmxCacheBuild, to: dstCache)
            stagedCache = dstCache
        }

        return BuiltGame(
            recipe: recipe,
            root: stagingDir,
            executable: dstExec,
            modsPreloaded: stagedMods,
            configINI: stagedConfig,
            assets: stagedAssets,
            mmxSourceCache: stagedCache
        )
    }
}

private final class CompilePhaseTracker: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var didEnterCompile = false

    func markCompileIfStarted(_ line: String) -> Bool {
        let isCompileLine = line.contains("--build") || line.trimmingCharacters(in: .whitespaces).hasPrefix("[")
        guard isCompileLine else { return false }
        lock.lock()
        defer { lock.unlock() }
        if didEnterCompile { return false }
        didEnterCompile = true
        return true
    }
}
