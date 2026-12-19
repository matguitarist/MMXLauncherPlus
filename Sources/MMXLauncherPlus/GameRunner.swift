import AppKit
import MMXLauncherPlusKit
import ProcessKit
import SwiftData

/// Starts and watches a built `snesrecomp` executable for one profile.
@MainActor
final class GameRunner {
    let profileID: UUID
    let startedAt = Date.now
    /// Captured stdout/stderr log for this run, inside `<DataFolder>/Logs/<profile>/`.
    let log: URL
    private let process: Shell.RunningCommand
    private let rom: TemporaryROM
    let donorSession: GameLaunch.DonorSession
    private(set) var stoppedByUser = false
    let gameFolder: URL
    let crashFilesBefore: Set<String>
    private(set) var pid: Int32 = 0

    static func logFolder(for profile: Profile) -> URL {
        DataFolder.logs.appending(path: profile.uuid.uuidString, directoryHint: .isDirectory)
    }

    static func config(for profile: Profile) -> URL {
        profile.gameFolder.appending(path: "config.ini")
    }

    enum StartError: Error, Equatable {
        case gameMissing
        case rom(GameLaunch.ROMProblem)
        case disc(GameLaunch.ROMProblem)
        case couldNotStart(String)

        var needsROM: Bool {
            switch self {
            case .rom(let problem), .disc(let problem): problem != .unwritable
            case .gameMissing, .couldNotStart: false
            }
        }

        var message: String {
            switch self {
            case .gameMissing:
                String(localized: "The game files of this profile are missing. Rebuild the game first.")
            case .rom(.missing):
                String(localized: "Your ROM can’t be found. If it was moved or deleted, choose it again.")
            case .rom(.changed):
                String(localized: "Your ROM has changed since it was verified. Choose it again.")
            case .rom(.unwritable):
                String(localized: "Unable to prepare your ROM for launch. There may not be enough space on the disk.")
            case .disc(.missing):
                String(localized: "Your disc can’t be found. If it was moved or deleted, choose it again.")
            case .disc(.changed):
                String(localized: "Your disc has changed since it was verified. Choose it again.")
            case .disc(.unwritable):
                String(localized: "Unable to unpack your disc. There may not be enough space on the disk.")
            case .couldNotStart(let reason):
                String(localized: "Unable to start the game: \(reason)")
            }
        }
    }

    init(
        profile: Profile,
        rom source: GameLaunch.ROM,
        donorROMs: [GameLaunch.ROM] = [],
        opensMenu: Bool = false,
        extraArguments: [String] = [],
        environment extra: [String: String] = [:],
        onExit: @escaping @MainActor (Int32) -> Void
    ) async throws(StartError) {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: profile.executable.path) else {
            throw .gameMissing
        }

        if profile.game.isDisc {
            let discs = DataFolder.discs
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws(GameLaunch.ROMProblem) in
                    try DiscCheck.playable(source.url, kind: source.kind, game: source.game, sha256: source.sha256, discs: discs)
                }
            }.value
            do { rom = .inPlace(try result.get()) } catch { throw .disc(error) }
        } else {
            do {
                rom = try await GameLaunch.prepareROM(source, root: DataFolder.runROM)
            } catch {
                throw .rom(error)
            }
        }

        let preparedDonors: GameLaunch.DonorSession
        do {
            preparedDonors = try await GameLaunch.prepareDonorROMs(
                donorROMs,
                for: profile.game,
                in: profile.gameFolder,
                temporaryRoot: DataFolder.runROM
            )
        } catch {
            rom.discard()
            throw .couldNotStart(error.localizedDescription)
        }
        donorSession = preparedDonors

        let logs = Self.logFolder(for: profile)
        try? fm.createDirectory(at: logs, withIntermediateDirectories: true)
        Self.pruneLogs(in: logs, keep: 4)
        let stamp = Date.now.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false))
            .replacingOccurrences(of: ":", with: "-")
        log = logs.appending(path: "\(stamp).log")
        fm.createFile(atPath: log.path, contents: nil)

        profileID = profile.uuid
        gameFolder = profile.gameFolder
        crashFilesBefore = GameReport.report.crashFiles(in: profile.gameFolder)

        try? fm.createDirectory(at: profile.savesFolder, withIntermediateDirectories: true)
        GameLaunch.removeRomConfig(in: profile.gameFolder)

        let options = Shell.Options(
            directory: profile.gameFolder,
            environment: extra,
            stdout: .file(log),
            stderr: .merged
        )
        let rom = rom
        let gameDir = profile.gameFolder
        let arguments = profile.game.isDisc
            ? GameLaunch.discArguments(disc: rom.url, menu: opensMenu, extra: extraArguments)
            : GameLaunch.arguments(rom: rom.url, config: Self.config(for: profile), extra: extraArguments)
        do {
            process = try Shell.start(
                profile.executable.path,
                arguments,
                options: options
            ) { output in
                let status = output.signal ?? output.status
                rom.discard()
                preparedDonors.cleanup(in: gameDir)
                GameLaunch.removeRomConfig(in: gameDir)
                Task { @MainActor in
                    onExit(status)
                }
            }
        } catch {
            rom.discard()
            preparedDonors.cleanup(in: gameDir)
            GameLaunch.removeRomConfig(in: gameDir)
            throw .couldNotStart(error.localizedDescription)
        }
        pid = process.pid
    }

    var isRunning: Bool { process.isRunning }

    func stop() {
        stoppedByUser = true
        process.stop()
    }

    /// Keeps the newest `keep` log files in `folder`, so with the current run there are at most `keep + 1`.
    static func pruneLogs(in folder: URL, keep: Int) {
        let fm = FileManager.default
        let logs = ((try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for old in logs.dropFirst(keep) {
            try? fm.removeItem(at: old)
        }
    }
}

extension RomSource {
    var launchROM: GameLaunch.ROM {
        resolvedLaunchROM().rom
    }

    func resolvedLaunchROM() -> (url: URL, rom: GameLaunch.ROM) {
        let resolvedURL = url
        let rom = GameLaunch.ROM(
            url: resolvedURL,
            game: game,
            kind: ROMCheck.Kind(rawValue: kindRaw) ?? .file,
            member: member,
            sha256: sha256
        )
        return (resolvedURL, rom)
    }
}

extension AppModel {
    var isPlaying: Bool { playStartedAt != nil || startingGame }

    /// `menu` opens a PlayStation port's own menu first, where its display, sound, controls, mods and memory cards are set.
    func play(menu: Bool = false, extraArguments: [String] = [], environment: [String: String] = [:]) async {
        guard game == nil, !startingGame, install == nil, let profile = currentProfile else { return }
        startingGame = true
        defer { startingGame = false }
        playFailure = nil
        lastGameFailure = nil

        guard let source = rom(for: profile.game) else {
            playFailure = profile.game.isDisc ? .disc(.missing) : .rom(.missing)
            return
        }

        log.post(.info, "Starting \(profile.name) (\(profile.gameVersion)) from \(profile.gameFolder.path)", source: "Play")
        let (mainURL, launchROM) = source.resolvedLaunchROM()
        var scopedAccesses: [(URL, Bool)] = [(mainURL, mainURL.startAccessingSecurityScopedResource())]

        var donorLaunchROMs: [GameLaunch.ROM] = []
        if profile.game == .x1 {
            for donorGame in [Game.x2, Game.x3] {
                guard let donorSource = rom(for: donorGame) else { continue }
                let (donorURL, donorROM) = donorSource.resolvedLaunchROM()
                scopedAccesses.append((donorURL, donorURL.startAccessingSecurityScopedResource()))
                donorLaunchROMs.append(donorROM)
            }
        }

        let releases = scopedAccesses
        let stopAccesses: @Sendable () -> Void = {
            for (url, active) in releases where active {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let runner = try await GameRunner(
                profile: profile,
                rom: launchROM,
                donorROMs: donorLaunchROMs,
                opensMenu: menu,
                extraArguments: extraArguments,
                environment: environment
            ) { [weak self] status in
                stopAccesses()
                self?.gameEnded(status: status)
            }
            for (key, path) in runner.donorSession.wiredResources.sorted(by: { $0.key < $1.key }) {
                log.post(.info, "Wired donor ROM \(key) -> \(path)", source: "Mods")
            }
            for (donorGame, problem) in runner.donorSession.failures.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                log.post(.warning, "Skipped \(donorGame.shortName) donor ROM (\(problem))", source: "Mods")
            }
            game = runner
        } catch {
            stopAccesses()
            log.post(.error, "\(error.message) (\(error))", source: "Play")
            playFailure = error
        }
    }

    func stopGame() {
        if game != nil {
            log.post(.info, "Stop", source: "Play")
        }
        game?.stop()
    }

    private func gameEnded(status: Int32) {
        guard let game else { return }
        let profiles = (try? context.fetch(FetchDescriptor<Profile>())) ?? []
        if let profile = profiles.first(where: { $0.uuid == game.profileID }) {
            profile.playTime += Date.now.timeIntervalSince(game.startedAt)
            profile.lastPlayedAt = .now
            try? context.save()
        }

        let crashFiles = GameReport.report.crashFiles(in: game.gameFolder)
        if ProblemReport.isFailure(
            status: status,
            stoppedByUser: game.stoppedByUser,
            crashFilesBefore: game.crashFilesBefore,
            after: crashFiles
        ) {
            lastGameFailure = GameFailure(
                profile: game.profileID,
                log: game.log,
                status: status,
                pid: game.pid,
                gameFolder: game.gameFolder,
                newCrashFiles: crashFiles.subtracting(game.crashFilesBefore).sorted()
            )
        }

        let seconds = Int(Date.now.timeIntervalSince(game.startedAt))
        log.post(
            status == 0 || game.stoppedByUser ? .info : .error,
            "The game ended after \(seconds) s with status \(status)\(game.stoppedByUser ? " (stopped)" : ""). Log: \(game.log.path)",
            source: "Play"
        )
        self.game = nil
    }
}

struct GameFailure: Equatable {
    var profile: UUID
    var log: URL
    var status: Int32
    var pid: Int32
    var gameFolder: URL
    var newCrashFiles: [String]
}

struct LogSheetItem: Identifiable, Equatable {
    var log: URL
    var profileName: String
    var id: URL { log }
}

extension AppModel {
    func latestGameLog(for profile: Profile) -> URL? {
        if let failure = lastGameFailure, failure.profile == profile.uuid,
           FileManager.default.fileExists(atPath: failure.log.path) {
            return failure.log
        }
        let folder = GameRunner.logFolder(for: profile)
        let logs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "log" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        return logs.first
    }

    func showGameLog(for profile: Profile? = nil) {
        let target = profile ?? currentProfile
        if let target, let logURL = latestGameLog(for: target) {
            logSheet = LogSheetItem(log: logURL, profileName: target.name)
            return
        }
        if let failure = lastGameFailure {
            let name = target?.name ?? activeGame.displayName
            logSheet = LogSheetItem(log: failure.log, profileName: name)
        }
    }

    static var reportFolder: URL {
        Store.isOverridden ? DataFolder.url.appending(path: "Reports", directoryHint: .isDirectory) : URL.desktopDirectory
    }

    @discardableResult
    func reportProblem(reveal: Bool = true) async -> URL? {
        guard let failure = lastGameFailure else { return nil }
        let profile = profiles.first { $0.uuid == failure.profile } ?? currentProfile
        let files = GameReport.files(game: failure.gameFolder, sessionLog: failure.log, pid: failure.pid)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let about = """
        MMX Launcher Plus \(version)
        \(profile?.game.executableName ?? activeGame.executableName), recipe \(profile?.gameVersion ?? "?")
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString), arm64
        Exit code: \(failure.status)
        New crash files: \(failure.newCrashFiles.isEmpty ? "none" : failure.newCrashFiles.joined(separator: ", "))
        Date: \(Date.now.formatted(.iso8601))

        What happened, and roughly when:

        """
        let folder = Self.reportFolder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let zip = try await GameReport.report.makeZip(
                files: files,
                about: about,
                in: folder,
                game: profile?.game.executableName ?? activeGame.executableName
            )
            log.post(.info, "Saved a problem report with \(files.count) files: \(zip.path)", source: "Report")
            if reveal {
                NSWorkspace.shared.activateFileViewerSelecting([zip])
            }
            reportError = nil
            return zip
        } catch {
            log.post(.error, "Report a Problem failed: \(error)", source: "Report")
            reportError = error == .nothingToReport
                ? String(localized: "The game left nothing to report.")
                : String(localized: "Unable to save the report. There may not be enough space on the disk.")
            return nil
        }
    }
}
