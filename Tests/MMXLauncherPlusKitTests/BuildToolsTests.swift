import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("BuildTools")
struct BuildToolsTests {
    @Test("Pinned CMake, Ninja, and Python URLs and SHA-256s are valid 64-hex digests")
    func pinnedToolsMetadata() {
        let hexChars = CharacterSet(charactersIn: "0123456789abcdef")

        for tool in BuildTools.allPinnedTools {
            #expect(!tool.name.isEmpty)
            #expect(!tool.version.isEmpty)
            #expect(tool.url.scheme == "https")
            #expect(!tool.executable.isEmpty)
            #expect(tool.sha256.count == 64)
            #expect(tool.sha256.unicodeScalars.allSatisfy { hexChars.contains($0) })
            #expect(tool.markerName == "\(tool.name).sha256")
        }

        #expect(BuildTools.cmake.sha256 == "e1fb288543e4eb2a410e385ecebc64323bda51f0205782f2b094ccd5d572ca2d")
        #expect(BuildTools.ninja.sha256 == "c99048673aa765960a99cf10c6ddb9f1fad506099ff0a0e137ad8960a88f321b")
        #expect(BuildTools.python.url.absoluteString.contains("aarch64-apple-darwin"))
        #expect(BuildTools.python.url.absoluteString.contains("cpython-3.12."))
        #expect(BuildTools.python.sha256 == "3bd0bed8be496ce15ab7cd4e6d0426a43d72c238c3e101a618f078b8204ce937")
    }

    @Test("cmakeBaseArguments isolates prefix paths and targets arm64")
    func cmakeBaseArguments() {
        let base = BuildTools.cmakeBaseArguments()
        #expect(base.contains("-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"))
        #expect(base.contains("-DCMAKE_OSX_ARCHITECTURES=arm64"))
        #expect(base.contains("-G"))
        #expect(base.contains("Ninja"))

        let ninja = URL(fileURLWithPath: "/tmp/tools/ninja-1.13.2/ninja")
        let withNinja = BuildTools.cmakeBaseArguments(ninja: ninja)
        #expect(withNinja.contains("-DCMAKE_IGNORE_PREFIX_PATH=/opt/homebrew;/usr/local"))
        #expect(withNinja.contains("-DCMAKE_OSX_ARCHITECTURES=arm64"))
        #expect(withNinja.contains("-DCMAKE_MAKE_PROGRAM=/tmp/tools/ninja-1.13.2/ninja"))
    }

    @Test("ToolStatus reports clean missing state in an empty temp folder and tracks SHA-256 markers")
    func markerCheckingAndToolStatus() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appending(path: "mmx-buildtools-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let emptyStatus = BuildTools.checkStatus(in: tempRoot)
        #expect(!emptyStatus.hasCMake)
        #expect(!emptyStatus.hasNinja)
        #expect(!emptyStatus.hasPython)
        #expect(!emptyStatus.isReady)

        // Marker alone without executable is not ready.
        try BuildTools.cmake.sha256.write(
            to: BuildTools.markerURL(for: BuildTools.cmake, in: tempRoot),
            atomically: true,
            encoding: .utf8
        )
        #expect(!BuildTools.isToolReady(BuildTools.cmake, in: tempRoot))

        // Non-executable file with valid marker is not ready.
        let cmakeExec = BuildTools.executableURL(for: BuildTools.cmake, in: tempRoot)
        try fm.createDirectory(at: cmakeExec.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("#!/bin/sh\n".utf8).write(to: cmakeExec)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: cmakeExec.path)
        #expect(!BuildTools.isToolReady(BuildTools.cmake, in: tempRoot))

        // Executable file with wrong marker hash is not ready.
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cmakeExec.path)
        try String(repeating: "0", count: 64).write(
            to: BuildTools.markerURL(for: BuildTools.cmake, in: tempRoot),
            atomically: true,
            encoding: .utf8
        )
        #expect(!BuildTools.isToolReady(BuildTools.cmake, in: tempRoot))

        // Valid executables + matching SHA-256 markers mark all isolated tools ready.
        for tool in BuildTools.allPinnedTools {
            let execURL = BuildTools.executableURL(for: tool, in: tempRoot)
            try fm.createDirectory(at: execURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("#!/bin/sh\nexit 0\n".utf8).write(to: execURL)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)
            try (tool.sha256.uppercased() + "\n").write(
                to: BuildTools.markerURL(for: tool, in: tempRoot),
                atomically: true,
                encoding: .utf8
            )
            #expect(BuildTools.isToolReady(tool, in: tempRoot))
        }

        let readyStatus = BuildTools.checkStatus(
            in: tempRoot,
            homeDirectory: tempRoot.appending(path: "missing-home", directoryHint: .isDirectory),
            pathEnvironment: ""
        )
        #expect(readyStatus.hasCMake)
        #expect(readyStatus.hasNinja)
        #expect(readyStatus.hasPython)
        #expect(!readyStatus.hasCargo)
        #expect(!readyStatus.isReady)
    }

    @Test("findCargo checks ~/.cargo/bin/cargo and PATH and throws missingCargo when absent")
    func cargoLookup() throws {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appending(path: "mmx-cargo-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        #expect(throws: BuildTools.BuildToolsError.missingCargo) {
            try BuildTools.findCargo(homeDirectory: tempRoot, pathEnvironment: "")
        }

        let pathBin = tempRoot.appending(path: "bin", directoryHint: .isDirectory)
        try fm.createDirectory(at: pathBin, withIntermediateDirectories: true)
        let pathCargo = pathBin.appending(path: "cargo")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: pathCargo)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: pathCargo.path)

        let foundInPath = try BuildTools.findCargo(homeDirectory: tempRoot, pathEnvironment: pathBin.path)
        #expect(foundInPath.path == pathCargo.path)

        let rustupBin = tempRoot.appending(path: ".cargo/bin", directoryHint: .isDirectory)
        try fm.createDirectory(at: rustupBin, withIntermediateDirectories: true)
        let rustupCargo = rustupBin.appending(path: "cargo")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: rustupCargo)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rustupCargo.path)

        let preferredRustup = try BuildTools.findCargo(homeDirectory: tempRoot, pathEnvironment: pathBin.path)
        #expect(preferredRustup.path == rustupCargo.path)
    }
}
