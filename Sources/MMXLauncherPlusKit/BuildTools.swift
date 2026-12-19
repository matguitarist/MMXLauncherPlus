import ArchiveKit
import DownloadKit
import Foundation
import ProcessKit

/// Isolated macOS Apple Silicon build toolchain (`CMake`, `Ninja`, standalone Python 3.12+)
/// plus verification of Apple Command Line Tools (`clang`, `git`) and Rust (`cargo`) for `snesrecomp`.
///
/// `snesrecomp` fetches and builds SDL3 3.4.10 statically via CMake `FetchContent`,
/// so no Homebrew libraries or separate SDL2 build are needed.
public enum BuildTools {
    /// Minimum macOS deployment target passed to CMake when building `snesrecomp` targets.
    public static let deploymentTarget = "14.0"

    /// Returns `caches` unless its path contains a space (which CMake/Ninja reject), falling back to `temporary`.
    public static func root(caches: URL, temporary: URL) -> URL {
        caches.path.contains(" ") ? temporary : caches
    }

    /// A pinned, SHA-256-verified build tool archive.
    public struct PinnedTool: Equatable, Sendable {
        public var name: String
        public var version: String
        public var url: URL
        public var sha256: String
        public var executable: String

        public init(name: String, version: String, url: URL, sha256: String, executable: String) {
            self.name = name
            self.version = version
            self.url = url
            self.sha256 = sha256
            self.executable = executable
        }

        /// Directory name under `<toolsRoot>/` where the unpacked tool lives.
        public var folderName: String { "\(name)-\(version)" }

        /// Marker file name stored inside `<toolsRoot>/` (`cmake.sha256`, `ninja.sha256`, `python.sha256`).
        public var markerName: String { "\(name).sha256" }
    }

    /// Verified Apple Command Line Tools executables required for C/C++ compilation and git checkouts.
    public struct CommandLineTools: Equatable, Sendable {
        public var clang: URL
        public var git: URL

        public init(clang: URL, git: URL) {
            self.clang = clang
            self.git = git
        }
    }

    /// Resolved executable paths for an isolated `snesrecomp` build toolchain.
    public struct PreparedTools: Equatable, Sendable {
        public var cmake: URL
        public var ninja: URL
        public var python: URL
        /// Nil when only a PlayStation game is built: `psxrecomp` needs no Rust.
        public var cargo: URL?
        public var toolsRoot: URL

        public init(cmake: URL, ninja: URL, python: URL, cargo: URL?, toolsRoot: URL) {
            self.cmake = cmake
            self.ninja = ninja
            self.python = python
            self.cargo = cargo
            self.toolsRoot = toolsRoot
        }

        /// Clean `PATH` prioritizing the prepared tools and system directories without Homebrew.
        public var pathEnvironment: String {
            [
                cmake.deletingLastPathComponent().path,
                ninja.deletingLastPathComponent().path,
                python.deletingLastPathComponent().path,
                cargo?.deletingLastPathComponent().path,
                "/usr/bin",
                "/bin",
                "/usr/sbin",
                "/sbin",
            ].compactMap(\.self).joined(separator: ":")
        }
    }

    /// Snapshot of whether host and isolated build tools are currently available.
    public struct ToolStatus: Equatable, Sendable {
        public var hasCommandLineTools: Bool
        public var hasCargo: Bool
        public var hasCMake: Bool
        public var hasNinja: Bool
        public var hasPython: Bool

        public init(
            hasCommandLineTools: Bool,
            hasCargo: Bool,
            hasCMake: Bool,
            hasNinja: Bool,
            hasPython: Bool
        ) {
            self.hasCommandLineTools = hasCommandLineTools
            self.hasCargo = hasCargo
            self.hasCMake = hasCMake
            self.hasNinja = hasNinja
            self.hasPython = hasPython
        }

        /// `true` when all host and isolated tools are present and verified.
        public var isReady: Bool {
            hasCommandLineTools && hasCargo && hasCMake && hasNinja && hasPython
        }
    }

    /// Typed errors reported while validating or preparing build tools.
    public enum BuildToolsError: Error, Equatable, Sendable {
        case missingCommandLineTools
        case missingCargo
        case pathContainsSpace(String)
        case timedOut(tool: String)
        case downloadFailed(tool: String, details: String)
        case checksumMismatch(tool: String)
        case extractionFailed(tool: String, details: String)
    }

    // MARK: - Pinned Tool Definitions

    /// Pinned universal macOS CMake binary (reused from `zOracleLauncherPlus`).
    public static let cmake = PinnedTool(
        name: "cmake",
        version: "4.5.1",
        url: URL(string: "https://github.com/Kitware/CMake/releases/download/v4.5.1/cmake-4.5.1-macos-universal.tar.gz")!,
        sha256: "e1fb288543e4eb2a410e385ecebc64323bda51f0205782f2b094ccd5d572ca2d",
        executable: "cmake-4.5.1-macos-universal/CMake.app/Contents/bin/cmake"
    )

    /// Pinned macOS Ninja binary (reused from `zOracleLauncherPlus`).
    public static let ninja = PinnedTool(
        name: "ninja",
        version: "1.13.2",
        url: URL(string: "https://github.com/ninja-build/ninja/releases/download/v1.13.2/ninja-mac.zip")!,
        sha256: "c99048673aa765960a99cf10c6ddb9f1fad506099ff0a0e137ad8960a88f321b",
        executable: "ninja"
    )

    /// Pinned standalone Apple Silicon Python 3.12 (`astral-sh/python-build-standalone`, release `20261211`).
    /// Needed because macOS Command Line Tools ships Python 3.9.6, whereas `Pillow==12.3.0` requires Python 3.10+.
    public static let python = PinnedTool(
        name: "python",
        version: "3.12.16+20261211",
        url: URL(string: "https://github.com/astral-sh/python-build-standalone/releases/download/20261211/cpython-3.12.16%2B20261211-aarch64-apple-darwin-install_only_stripped.tar.gz")!,
        sha256: "3bd0bed8be496ce15ab7cd4e6d0426a43d72c238c3e101a618f078b8204ce937",
        executable: "python/bin/python3"
    )

    /// All downloadable isolated tools in preparation order.
    public static let allPinnedTools: [PinnedTool] = [cmake, ninja, python]

    // MARK: - Host Tool Detection

    /// Verifies that Apple Command Line Tools (`clang` and `git`) are installed and runnable.
    @discardableResult
    public static func findCommandLineTools() throws(BuildToolsError) -> CommandLineTools {
        guard let clang = resolveXCRunTool("clang"),
              let git = resolveXCRunTool("git"),
              verifyExecutableRuns(clang, arguments: ["--version"]),
              verifyExecutableRuns(git, arguments: ["--version"])
        else {
            throw .missingCommandLineTools
        }
        return CommandLineTools(clang: clang, git: git)
    }

    /// Finds the Rust `cargo` binary in `~/.cargo/bin/cargo` first, then in `PATH`.
    @discardableResult
    public static func findCargo(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        pathEnvironment: String? = ProcessInfo.processInfo.environment["PATH"]
    ) throws(BuildToolsError) -> URL {
        let fm = FileManager.default
        let rustupCargo = homeDirectory.appending(path: ".cargo/bin/cargo")
        if fm.isExecutableFile(atPath: rustupCargo.path) {
            return rustupCargo
        }

        if let pathEnvironment {
            for entry in pathEnvironment.split(separator: ":") where !entry.isEmpty {
                let candidate = URL(fileURLWithPath: String(entry), isDirectory: true).appending(path: "cargo")
                if fm.isExecutableFile(atPath: candidate.path) {
                    return candidate
                }
            }
        }

        throw .missingCargo
    }

    // MARK: - CMake Configuration

    /// Base CMake arguments isolating builds to native arm64 without Homebrew or MacPorts leakage.
    public static func cmakeBaseArguments() -> [String] {
        [
            "-G", "Ninja",
            "-DCMAKE_BUILD_TYPE=Release",
            "-DCMAKE_OSX_ARCHITECTURES=arm64",
            "-DCMAKE_OSX_DEPLOYMENT_TARGET=\(deploymentTarget)",
            "-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local",
        ]
    }

    /// Base CMake arguments including the prepared Ninja executable path.
    public static func cmakeBaseArguments(ninja: URL) -> [String] {
        cmakeBaseArguments() + ["-DCMAKE_MAKE_PROGRAM=\(ninja.path)"]
    }

    // MARK: - Status & Preparation

    /// Checks whether host and isolated tools are currently ready inside `toolsRoot`.
    public static func checkStatus(
        in toolsRoot: URL,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        pathEnvironment: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> ToolStatus {
        let hasCLT = (try? findCommandLineTools()) != nil
        let hasCargo = (try? findCargo(homeDirectory: homeDirectory, pathEnvironment: pathEnvironment)) != nil
        return ToolStatus(
            hasCommandLineTools: hasCLT,
            hasCargo: hasCargo,
            hasCMake: isToolReady(cmake, in: toolsRoot),
            hasNinja: isToolReady(ninja, in: toolsRoot),
            hasPython: isToolReady(python, in: toolsRoot)
        )
    }

    /// Path to a tool's SHA-256 marker file (`cmake.sha256`, `ninja.sha256`, `python.sha256`) inside `toolsRoot`.
    public static func markerURL(for tool: PinnedTool, in toolsRoot: URL) -> URL {
        toolsRoot.appending(path: tool.markerName)
    }

    /// Expected unpacked directory for `tool` inside `toolsRoot`.
    public static func toolDirectory(for tool: PinnedTool, in toolsRoot: URL) -> URL {
        toolsRoot.appending(path: tool.folderName, directoryHint: .isDirectory)
    }

    /// Expected executable URL for `tool` inside `toolsRoot`.
    public static func executableURL(for tool: PinnedTool, in toolsRoot: URL) -> URL {
        toolDirectory(for: tool, in: toolsRoot).appending(path: tool.executable)
    }

    /// Returns `true` when `tool`'s marker file in `toolsRoot` matches its pinned SHA-256 and the executable exists.
    public static func isToolReady(_ tool: PinnedTool, in toolsRoot: URL) -> Bool {
        let fm = FileManager.default
        let marker = markerURL(for: tool, in: toolsRoot)
        let executable = executableURL(for: tool, in: toolsRoot)
        guard fm.isExecutableFile(atPath: executable.path),
              let saved = try? String(contentsOf: marker, encoding: .utf8)
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased(),
              saved == tool.sha256.lowercased()
        else {
            return false
        }
        return true
    }

    /// Ensures Command Line Tools and Cargo exist on the host, then downloads and unpacks any missing or
    /// mismatched pinned tools (`cmake`, `ninja`, `python`) into `toolsRoot`.
    public static func prepare(
        in toolsRoot: URL,
        needsCargo: Bool = true,
        cancel: Shell.CancelFlag? = nil,
        onProgress: @escaping @Sendable (String) -> Void = { _ in }
    ) async throws -> PreparedTools {
        _ = try findCommandLineTools()
        let cargo = needsCargo ? try findCargo() : nil

        guard !toolsRoot.path.contains(" ") else {
            throw BuildToolsError.pathContainsSpace(toolsRoot.path)
        }

        try FileManager.default.createDirectory(at: toolsRoot, withIntermediateDirectories: true)

        let cmakeURL = try await prepareTool(cmake, in: toolsRoot, cancel: cancel, onProgress: onProgress)
        let ninjaURL = try await prepareTool(ninja, in: toolsRoot, cancel: cancel, onProgress: onProgress)
        let pythonURL = try await prepareTool(python, in: toolsRoot, cancel: cancel, onProgress: onProgress)

        return PreparedTools(
            cmake: cmakeURL,
            ninja: ninjaURL,
            python: pythonURL,
            cargo: cargo,
            toolsRoot: toolsRoot
        )
    }

    // MARK: - Private Helpers

    private static func resolveXCRunTool(_ name: String) -> URL? {
        guard let output = try? Shell.runSync(
            "/usr/bin/xcrun",
            ["--find", name],
            options: Shell.Options(timeout: .seconds(15))
        ), output.succeeded else {
            return nil
        }
        let path = output.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty, FileManager.default.isExecutableFile(atPath: path) else {
            return nil
        }
        return URL(fileURLWithPath: path)
    }

    private static func verifyExecutableRuns(_ url: URL, arguments: [String]) -> Bool {
        guard let output = try? Shell.runSync(
            url.path,
            arguments,
            options: Shell.Options(timeout: .seconds(15))
        ) else {
            return false
        }
        return output.succeeded
    }

    private static func prepareTool(
        _ tool: PinnedTool,
        in toolsRoot: URL,
        cancel: Shell.CancelFlag?,
        onProgress: @escaping @Sendable (String) -> Void
    ) async throws -> URL {
        let executable = executableURL(for: tool, in: toolsRoot)
        if isToolReady(tool, in: toolsRoot) {
            onProgress("\(tool.name) \(tool.version) ready")
            return executable
        }

        let fm = FileManager.default
        let toolDir = toolDirectory(for: tool, in: toolsRoot)
        let marker = markerURL(for: tool, in: toolsRoot)
        try? fm.removeItem(at: toolDir)
        try? fm.removeItem(at: marker)

        let downloadsDir = toolsRoot.appending(path: "downloads", directoryHint: .isDirectory)
        let archive = downloadsDir.appending(path: tool.url.lastPathComponent)
        defer {
            try? fm.removeItem(at: archive)
            if let contents = try? fm.contentsOfDirectory(atPath: downloadsDir.path), contents.isEmpty {
                try? fm.removeItem(at: downloadsDir)
            }
        }

        onProgress("Downloading \(tool.name) \(tool.version)…")
        do {
            try await Download.file(
                tool.url,
                to: archive,
                sha256: tool.sha256,
                options: DownloadOptions(userAgent: "MMXLauncherPlus", retry: .standard)
            )
        } catch DownloadError.checksumMismatch {
            throw BuildToolsError.checksumMismatch(tool: tool.name)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .timedOut {
            throw BuildToolsError.timedOut(tool: tool.name)
        } catch {
            throw BuildToolsError.downloadFailed(tool: tool.name, details: error.localizedDescription)
        }

        if cancel?.isCancelled == true { throw CancellationError() }

        onProgress("Unpacking \(tool.name) \(tool.version)…")
        let staging = toolsRoot.appending(path: "\(tool.folderName).partial", directoryHint: .isDirectory)
        try? fm.removeItem(at: staging)
        defer { try? fm.removeItem(at: staging) }

        do {
            if tool.url.pathExtension.lowercased() == "zip" {
                try await Zip.unpack(
                    archive,
                    into: staging,
                    replacing: true,
                    replaced: .delete,
                    dropsQuarantine: true,
                    cancel: cancel
                )
            } else {
                try await AnyArchive.unpack(
                    archive,
                    into: staging,
                    replacing: true,
                    replaced: .delete,
                    dropsQuarantine: true,
                    cancel: cancel
                )
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw BuildToolsError.extractionFailed(tool: tool.name, details: error.localizedDescription)
        }

        let stagedExec = staging.appending(path: tool.executable)
        guard fm.isExecutableFile(atPath: stagedExec.path) else {
            throw BuildToolsError.extractionFailed(
                tool: tool.name,
                details: "Missing expected executable at \(tool.executable)"
            )
        }

        do {
            try fm.moveItem(at: staging, to: toolDir)
            try (tool.sha256 + "\n").write(to: marker, atomically: true, encoding: .utf8)
        } catch {
            try? fm.removeItem(at: toolDir)
            try? fm.removeItem(at: marker)
            throw BuildToolsError.extractionFailed(tool: tool.name, details: error.localizedDescription)
        }

        return executable
    }
}
