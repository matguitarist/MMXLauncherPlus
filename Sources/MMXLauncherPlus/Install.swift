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
    /// What Try Again builds again: the profile being rebuilt, and the upstream release it was updating to.
    var target: UUID?
    var update: EngineUpdate?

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
        case .generate: game.isDisc ? String(localized: "Generating C from your disc") : String(localized: "Generating C from your ROM")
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
            String(localized: "Your verified file couldn’t be found. Choose it again, then retry.")
        case .romExtractionFailed:
            String(localized: "Unable to read the game from your file. Show Log has the details.")
        case .fetchFailed:
            String(localized: "Unable to fetch the pinned sources from GitHub. Check your connection and try again.")
        case .wrongCommit(let repo, _, _):
            String(localized: "The checked-out commit for \(repo) didn’t match the pinned recipe.")
        case .buildFailed(let step, _):
            switch step {
            case .generate:
                String(localized: "Generating C from your game failed. Show Log has the details.")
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

extension ProfileBuilder.Failure {
    var reason: String {
        switch self {
        case .missingExecutable:
            String(localized: "The build has no game executable in it.")
        case .copyFailed:
            String(localized: "The game files couldn’t be put in place. There may not be enough space on the disk.")
        case .keepSavesFailed:
            String(localized: "The profile’s saves couldn’t be preserved.")
        }
    }
}

extension AppModel {
    /// Builds `game` into a new profile, or into `target`: with `update`'s sources, or the version `target` should have.
    func startInstall(for game: Game = .x1, rebuilding target: Profile? = nil, update: EngineUpdate? = nil) {
        let targetGame = target?.game ?? game
        guard installTask == nil,
              !isPlaying,
              let recipe = recipe(for: targetGame, rebuilding: target, update: update),
              let source = rom(for: targetGame)
        else { return }

        var romInput = GameBuilder.ROMInput(
            url: source.url,
            kind: ROMCheck.Kind(rawValue: source.kindRaw) ?? .file,
            member: source.member
        )
        let romSHA256 = source.sha256

        install = InstallState(game: targetGame, version: recipe.version, target: target?.uuid, update: update)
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
                        needsCargo: !targetGame.isDisc,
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

                if let target, ProfileBuilder.hasSaves(in: target.gameFolder),
                   await backUpSaves(target, label: String(localized: "before rebuild")) == nil {
                    install?.failure = String(localized: "The saves couldn’t be backed up, so nothing was rebuilt. \(backupError ?? "")")
                    return
                }

                let chosen = romInput.url
                let scoped = chosen.startAccessingSecurityScopedResource()
                defer {
                    if scoped { chosen.stopAccessingSecurityScopedResource() }
                }
                if targetGame.isDisc {
                    let discs = DataFolder.discs, kind = romInput.kind
                    do {
                        romInput.url = try await Task.detached(priority: .userInitiated) {
                            try DiscCheck.playable(chosen, kind: kind, game: targetGame, sha256: romSHA256, discs: discs)
                        }.value
                    } catch let problem as GameLaunch.ROMProblem {
                        log.post(.error, "The disc can't be used: \(problem)", source: "Build")
                        install?.failure = GameRunner.StartError.disc(problem).message
                        return
                    }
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

                if let target {
                    let info = ProfileBuilder.Info(
                        game: recipe.game,
                        version: recipe.version,
                        installedAt: target.installedAt,
                        romSHA256: romSHA256,
                        commit: recipe.commit
                    )
                    let targetFolder = target.folder
                    let gameFolder = try await Task.detached(priority: .userInitiated) {
                        try ProfileBuilder.update(built: built, in: targetFolder, info: info)
                    }.value

                    target.gameVersion = recipe.version
                    try? context.save()

                    selection = target.uuid
                    forceWelcome = false
                    log.post(.info, "Rebuilt \(target.name) with recipe \(recipe.version) in \(gameFolder.path); saves, config.ini, and mod state preserved", source: "Build")
                    install?.finishedName = target.name
                    try? await Task.sleep(for: .seconds(1))
                    install = nil
                    sidebar = SidebarItem(recipe.game)
                    return
                }

                let uuid = UUID()
                let profileFolder = DataFolder.profiles.appending(path: uuid.uuidString, directoryHint: .isDirectory)
                let info = ProfileBuilder.Info(game: recipe.game, version: recipe.version, romSHA256: romSHA256, commit: recipe.commit)
                let gameFolder = try await Task.detached(priority: .userInitiated) {
                    try ProfileBuilder.install(built: built, into: profileFolder, info: info)
                }.value

                let profileName = uniqueProfileName(base: recipe.game.displayName)
                let profile = Profile(name: profileName, gameVersion: recipe.version, game: recipe.game)
                profile.uuid = uuid
                profile.installedAt = info.installedAt
                context.insert(profile)
                try? context.save()

                selection = uuid
                forceWelcome = false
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
            } catch let error as ProfileBuilder.Failure {
                log.post(.error, "Setting up profile failed: \(error)", source: "Build")
                install?.failure = String(localized: "MMX Launcher Plus couldn’t set up the profile. \(error.reason)")
            } catch {
                log.post(.error, "Build failed: \(error)", source: "Build")
                install?.failure = String(localized: "Unable to build the game: \(error.localizedDescription)")
            }
        }
    }

    private func uniqueProfileName(base: String) -> String {
        let taken = Set(profiles.map(\.name))
        if !taken.contains(base) { return base }
        var number = 2
        while taken.contains("\(base) \(number)") { number += 1 }
        return "\(base) \(number)"
    }

    func retryInstall() {
        let failed = install
        let target = failed?.target.flatMap { uuid in profiles.first { $0.uuid == uuid } }
        install = nil
        // The profile being rebuilt was deleted meanwhile: building a new one isn't what Try Again says.
        if failed?.target != nil, target == nil { return }
        startInstall(for: failed?.game ?? activeGame, rebuilding: target, update: failed?.update)
    }

    func recipe(for game: Game, rebuilding target: Profile?, update: EngineUpdate?) -> BuildRecipe? {
        if let update { return BuildRecipe.current(for: game)?.building(update) }
        guard let target else { return BuildRecipe.current(for: game) }
        return BuildRecipe.rebuilding(
            game: game,
            installedVersion: target.gameVersion,
            installedCommit: ProfileBuilder.Info.read(from: target.folder)?.commit
        )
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
}
