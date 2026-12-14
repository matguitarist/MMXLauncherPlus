import Foundation
import MMXLauncherPlusKit
import ProcessKit
import SwiftData

/// Progress state shown on `InstallPage` while preparing tools and building a game locally.
struct InstallState: Equatable {
    enum Step: Int, CaseIterable, Comparable {
        case tools
        case sources
        case generate
        case compile
        case check
        case stage

        static func < (lhs: Step, rhs: Step) -> Bool {
            lhs.rawValue < rhs.rawValue
        }

        init(_ step: GameBuilder.Step) {
            switch step {
            case .sources: self = .sources
            case .generate: self = .generate
            case .compile: self = .compile
            case .check: self = .check
            }
        }
    }

    enum MissingTool: Equatable {
        case commandLineTools
        case cargo
    }

    static let maxLogLines = 6

    var game: Game = .x1
    var step: Step = .tools
    var version: String = BuildRecipe.x1.version
    var compiled = 0
    var compileTotal = 0
    var logTail: [String] = []
    var failure: String?
    var missingTools: [MissingTool] = []
    var finishedName: String?

    mutating func appendLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        logTail.append(trimmed)
        if logTail.count > Self.maxLogLines {
            logTail.removeFirst(logTail.count - Self.maxLogLines)
        }
    }

    func title(of step: Step) -> String {
        switch step {
        case .tools: String(localized: "Checking build tools")
        case .sources: String(localized: "Fetching pinned sources")
        case .generate: String(localized: "Generating C from your ROM")
        case .compile: String(localized: "Compiling (a few minutes)")
        case .check: String(localized: "Verifying arm64 binary")
        case .stage: String(localized: "Setting up profile")
        }
    }

    var title: String {
        if let finishedName {
            return String(localized: "\(finishedName) Is Ready")
        }
        return String(localized: "Building \(game.displayName)")
    }
}

extension GameBuilder.Failure {
    var message: String {
        switch self {
        case .unsupportedGame(let game):
            String(localized: "\(game.displayName) cannot be built in this version yet.")
        case .pathContainsSpace:
            String(localized: "The build folder’s path has a space in it, which CMake and Ninja can’t use.")
        case .romMissing:
            String(localized: "The verified ROM file couldn’t be found. Choose it again, then retry.")
        case .romExtractionFailed:
            String(localized: "Unable to unpack the ROM from its archive. Show Log has the details.")
        case .fetchFailed:
            String(localized: "Unable to fetch the pinned sources from GitHub. Check your connection and try again.")
        case .wrongCommit(let repo, _, _):
            String(localized: "The checked-out commit for \(repo) didn’t match the pinned recipe.")
        case .buildFailed(let step, _):
            switch step {
            case .generate:
                String(localized: "Generating C from your ROM failed. Show Log has the details.")
            case .compile:
                String(localized: "Compiling the game failed. Show Log has the details.")
            case .sources:
                String(localized: "Preparing the sources failed. Show Log has the details.")
            case .check:
                String(localized: "Verifying the built binary failed. Show Log has the details.")
            }
        case .missingExecutable(let name):
            String(localized: "The build finished without producing \(name).")
        case .disallowedLinks:
            String(localized: "The built binary links against libraries outside macOS (Homebrew or /usr/local). Show Log has the details.")
        case .wrongArchitecture(let archs):
            String(localized: "Expected an Apple Silicon (arm64) binary, got “\(archs)”.")
        case .stagingFailed:
            String(localized: "Couldn’t stage the built game files into the profile. Show Log has the details.")
        }
    }
}

extension AppModel {
    func startInstall(for game: Game = .x1) {
        guard installTask == nil,
              let recipe = BuildRecipe.current(for: game),
              let source = rom(for: game)
        else { return }

        let romInput = GameBuilder.ROMInput(
            url: source.url,
            kind: ROMCheck.Kind(rawValue: source.kindRaw) ?? .file,
            member: source.member
        )

        install = InstallState(game: game, version: recipe.version)
        log.post(.info, "Building \(recipe.executable), recipe \(recipe.version) (\(recipe.shortCommit))", source: "Build")

        let cancel = Shell.CancelFlag()
        buildCancel = cancel

        installTask = Task {
            defer {
                installTask = nil
                buildCancel = nil
            }

            do {
                let buildLog = self.log
                let tools: BuildTools.PreparedTools
                do {
                    tools = try await BuildTools.prepare(
                        in: DataFolder.tools,
                        cancel: cancel,
                        onProgress: { line in
                            Task { @MainActor in
                                self.install?.appendLog(line)
                                buildLog.post(.debug, line, source: "Build")
                            }
                        }
                    )
                } catch let error as BuildTools.BuildToolsError {
                    switch error {
                    case .missingCommandLineTools:
                        install?.missingTools = [.commandLineTools]
                    case .missingCargo:
                        install?.missingTools = [.cargo]
                    default:
                        break
                    }
                    throw error
                }

                let scoped = romInput.url.startAccessingSecurityScopedResource()
                defer {
                    if scoped { romInput.url.stopAccessingSecurityScopedResource() }
                }

                let builder = GameBuilder(
                    recipe: recipe,
                    buildRoot: DataFolder.buildRoot,
                    tools: tools
                )
                let built = try await builder.build(
                    rom: romInput,
                    cancel: cancel,
                    progress: GameBuilder.Progress(
                        step: { step in
                            Task { @MainActor in
                                self.install?.step = InstallState.Step(step)
                            }
                        },
                        compiled: { done, total in
                            Task { @MainActor in
                                self.install?.compiled = done
                                self.install?.compileTotal = total
                            }
                        },
                        line: { line in
                            Task { @MainActor in
                                self.install?.appendLog(line)
                                buildLog.post(.debug, line, source: "Build")
                            }
                        }
                    )
                )
                defer { built.discard() }

                try Task.checkCancellation()
                install?.step = .stage

                let uuid = UUID()
                let profileFolder = DataFolder.profiles.appending(path: uuid.uuidString, directoryHint: .isDirectory)
                let gameFolder = try await Task.detached(priority: .userInitiated) {
                    try Self.installBuiltGame(built, into: profileFolder)
                }.value

                let profile = Profile(name: recipe.game.displayName, gameVersion: recipe.version, game: recipe.game)
                profile.uuid = uuid
                context.insert(profile)
                try? context.save()

                selection = uuid
                log.post(.info, "\(profile.name) \(recipe.version) is ready in \(gameFolder.path)", source: "Build")
                install?.finishedName = profile.name
                try? await Task.sleep(for: .seconds(1))
                install = nil
                sidebar = SidebarItem(recipe.game)
            } catch where error is CancellationError || Task.isCancelled {
                log.post(.info, "Build cancelled", source: "Build")
                install = nil
            } catch let error as BuildTools.BuildToolsError {
                log.post(.error, "\(error.message) (\(error))", source: "Build")
                install?.failure = error.message
            } catch let error as GameBuilder.Failure {
                log.post(.error, "\(error.message) (\(error))", source: "Build")
                install?.failure = error.message
            } catch {
                log.post(.error, "Build failed: \(error)", source: "Build")
                install?.failure = String(localized: "Unable to build the game: \(error.localizedDescription)")
            }
        }
    }

    func retryInstall() {
        let game = install?.game ?? activeGame
        install = nil
        startInstall(for: game)
    }

    func cancelInstall() {
        if let installTask {
            buildCancel?.cancel()
            installTask.cancel()
        } else {
            install = nil
        }
    }

    func installCommandLineTools() {
        log.post(.info, "Asking macOS to install the Command Line Tools", source: "Build")
        Task.detached {
            _ = try? await Shell.run("/usr/bin/xcode-select", ["--install"], options: Shell.Options(timeout: .seconds(30)))
        }
    }

    nonisolated private static func installBuiltGame(_ built: GameBuilder.BuiltGame, into profileFolder: URL) throws -> URL {
        let fm = FileManager.default
        let staging = profileFolder.deletingLastPathComponent().appending(path: profileFolder.lastPathComponent + ".partial", directoryHint: .isDirectory)
        try? fm.removeItem(at: staging)
        var finished = false
        defer { if !finished { try? fm.removeItem(at: staging) } }

        let gameDir = staging.appending(path: "game", directoryHint: .isDirectory)
        try fm.createDirectory(at: gameDir, withIntermediateDirectories: true)

        for item in try fm.contentsOfDirectory(at: built.root, includingPropertiesForKeys: nil) {
            try fm.copyItem(at: item, to: gameDir.appending(path: item.lastPathComponent))
        }
        try fm.createDirectory(at: gameDir.appending(path: "saves", directoryHint: .isDirectory), withIntermediateDirectories: true)

        if fm.fileExists(atPath: profileFolder.path) {
            _ = try fm.replaceItemAt(profileFolder, withItemAt: staging)
        } else {
            try fm.createDirectory(at: profileFolder.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.moveItem(at: staging, to: profileFolder)
        }
        finished = true
        return profileFolder.appending(path: "game", directoryHint: .isDirectory)
    }
}
