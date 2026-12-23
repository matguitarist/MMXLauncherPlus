import AchievementsKitUI
import AppKit
import AppShellUpdates
import AppTestKit
import ControllerKit
import FileKit
import LauncherKit
import LogKit
import LogKitUI
import MMXLauncherPlusKit
import ProcessKit
import SwiftData
import SwiftUI

// MMXLauncherPlus (MMX Launcher Plus)
//   MMXLauncherPlus                      the app
//   APP_STORE=<file> MMXLauncherPlus     use the database <file> (in /tmp) instead of the real one
//   APP_SNAPSHOT=<dir> MMXLauncherPlus   save PNGs of every page and Settings tab in light and dark mode, then quit
//   APP_SEED=1 MMXLauncherPlus           with APP_STORE: sample profiles and log lines for snapshots
//   MMXLauncherPlus --selftest           run the self-test on a /tmp store and quit with 0 or 1
//   APP_ACCENT=<id> MMXLauncherPlus      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 MMXLauncherPlus           draw the 4 pt grid and layout probes over the window

@main
struct MMXLauncherPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())

    init() {
        ThemeStore.configure(brand: AccentOption(id: "brand", name: "X-Buster Cobalt", shades: .init(light: 0x64A8FF, base: 0x1464D2, deep: 0x0D4AA6)))
    }

    var body: some Scene {
        Window("MMX Launcher Plus", id: "main") {
            ContentView()
                .environment(model)
                .whatsNew(app: "MMX Launcher Plus", repository: "matguitarist/MMXLauncherPlus")
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
                .frame(minWidth: 820, minHeight: 520)
                .modelContainer(model.container)
        }
        .defaultSize(width: 1000, height: 680)
        .windowToolbarStyle(.unified)
        .commands {
            SidebarCommands()
            ToolbarCommands()
            CommandGroup(replacing: .newItem) {
                Button("Choose ROM…") {
                    model.sidebar = SidebarItem(model.activeGame)
                    model.forceWelcome = true
                    model.showChooser = true
                }
                .keyboardShortcut("o")
                .disabled(model.isCheckingROM)
            }
            CommandMenu("Game") {
                Button("Play") {
                    model.sidebar = SidebarItem(model.activeGame)
                    model.forceWelcome = false
                    Task { await model.play() }
                }
                .keyboardShortcut("r")
                .disabled(model.isPlaying || model.install != nil || model.currentProfile == nil)

                Button("Stop") {
                    model.sidebar = SidebarItem(model.activeGame)
                    model.confirmStop = true
                }
                .keyboardShortcut(".")
                .disabled(!model.isPlaying)

                Divider()
                Button("Check for Game Updates") {
                    Task { await model.checkForRecipeUpdates(force: true) }
                }
                .disabled(model.checkingRecipes)
            }
            CommandMenu("Profile") {
                let profile = model.currentProfile
                let off = profile == nil || model.renameTarget != nil || model.deleteTarget != nil
                let busy = profile.map(model.isBusy) == true
                let canRebuild = !off && !busy && !model.isPlaying
                    && profile.flatMap { BuildRecipe.current(for: $0.game) } != nil
                    && profile.flatMap { model.rom(for: $0.game) } != nil

                Button("Rename…") { model.renameTarget = profile }
                    .disabled(off)
                Button("Duplicate") { if let profile { model.startDuplicate(profile) } }
                    .keyboardShortcut("d")
                    .disabled(off || model.duplicating || busy)
                Button("Show in Finder") { if let profile { model.reveal(profile) } }
                    .keyboardShortcut("r", modifiers: [.command, .option])
                    .disabled(off)
                let newer = profile.flatMap { model.updateOffer(for: $0) }
                Button(newer.map { String(localized: "Update to \($0.version)") } ?? String(localized: "Rebuild")) {
                    if let profile {
                        model.rebuildOutdatedProfile(profile)
                    }
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
                .disabled(!canRebuild)
                Divider()
                Button("Back Up Saves") { if let profile { model.startBackup(profile) } }
                    .keyboardShortcut("b")
                    .disabled(off || model.backingUp || model.backupsFor != nil)
                Button("Save Backups…") { model.backupsFor = profile }
                    .keyboardShortcut("b", modifiers: [.command, .shift])
                    .disabled(off || model.backupsFor != nil)
                Divider()
                Button("Delete…") { model.deleteTarget = profile }
                    .keyboardShortcut(.delete)
                    .disabled(off || busy)
            }
            PageCommands(pages: SidebarItem.allCases, title: \.title) { model.sidebar = $0 }
            StandardCommands(
                app: "MMX Launcher Plus",
                repository: "matguitarist/MMXLauncherPlus",
                updates: AppUpdates(isAvailable: AppUpdater.shared.isAvailable) { AppUpdater.shared.checkForUpdates() },
                about: { AboutCredits.show(versions: model.newestVersions) },
                log: .page { model.sidebar = .log },
                logShortcut: KeyboardShortcut("l", modifiers: [.command, .option])
            ) {
                Button("MegaManXSNESRecomp on GitHub") {
                    NSWorkspace.shared.open(Credits.megaManXRecomp)
                }
                Button("snesrecomp on GitHub") {
                    NSWorkspace.shared.open(Credits.snesrecomp)
                }
                Button("psxrecomp on GitHub") {
                    NSWorkspace.shared.open(Credits.psxrecomp)
                }
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
                .modelContainer(model.container)
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        _ = AppUpdater.shared
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@Observable
final class AppModel {
    var sidebar: SidebarItem? = .x1 {
        didSet {
            if let game = sidebar?.game {
                activeGame = game
                forceWelcome = false
                if let notice = crossGameNotice, notice.pageGame != game {
                    crossGameNotice = nil
                }
            }
        }
    }
    var activeGame: Game = .x1
    var settingsTab: SettingsTab = .general
    /// The connected controllers, for Settings › Controls and for the buttons a game starts with.
    let controllers = ControllerMonitor.forApp(defaults: Store.isOverridden ? nil : .standard)
    var language = AppLanguage.current {
        didSet { language.apply() }
    }
    var checksForUpdates = AppUpdater.shared.automaticallyChecks {
        didSet { AppUpdater.shared.automaticallyChecks = checksForUpdates }
    }

    let container: ModelContainer
    var context: ModelContext { container.mainContext }
    let log = Store.log
    let logViewer: LogViewerModel

    var welcomeStates: [Game: WelcomeState] = [:]
    var showChooser = false
    var crossGameNotice: CrossGameNotice?
    var selection: UUID?
    var forceWelcome = false

    var game: GameRunner? { didSet { playStartedAt = game?.startedAt } }
    var playStartedAt: Date?
    var startingGame = false
    var playFailure: GameRunner.StartError?
    var confirmStop = false
    var lastGameFailure: GameFailure?
    var logSheet: LogSheetItem?
    var reportError: String?

    var install: InstallState?
    var installTask: Task<Void, Never>?
    var buildCancel: Shell.CancelFlag?

    var recipeUpdateCache = RecipeUpdateCheck.Cache()
    var checkingRecipes = false
    var recipeCheckMessage: String?
    var recipeCheckError: String?

    var dataMove: (done: Int64, total: Int64)?
    var dataMoveError: String?
    var dataFolderMoves = 0

    var showsArt: Bool = UserDefaults.standard.object(forKey: AppModel.showsArtKey) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(showsArt, forKey: Self.showsArtKey)
            refreshArt()
        }
    }
    var artFolder: URL? = UserDefaults.standard.string(forKey: AppModel.artFolderKey).map { URL(fileURLWithPath: $0, isDirectory: true) } {
        didSet {
            if let artFolder {
                UserDefaults.standard.set(artFolder.path, forKey: Self.artFolderKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.artFolderKey)
            }
            refreshArt()
        }
    }
    var gameArt: [Game: GameArt] = [:]

    let achievements: AchievementsLibrary<Game> = .mmx()

    var renameTarget: Profile?
    var deleteTarget: Profile?
    var duplicating = false
    var profileMessage: ProfileMessage?
    var backupsFor: Profile?
    var modsFor: Profile?
    var backingUp = false
    var backupMessage: String?
    var backupError: String?

    init(container: ModelContainer) {
        self.container = container
        logViewer = LogViewerModel(store: Store.log)
        for game in Game.allCases where rom(for: game) != nil {
            welcomeStates[game] = .ready
        }
    }

    var isCheckingROM: Bool {
        welcomeStates.values.contains {
            if case .checking = $0 { return true }
            return false
        }
    }

    func welcomeState(for game: Game) -> WelcomeState {
        if let state = welcomeStates[game] {
            return state
        }
        return rom(for: game) != nil ? .ready : .empty
    }

    var profiles: [Profile] {
        (try? context.fetch(FetchDescriptor<Profile>(sortBy: [SortDescriptor(\.installedAt, order: .reverse)]))) ?? []
    }

    func profiles(for game: Game) -> [Profile] {
        profiles.filter { $0.game == game }
    }

    func profile(for game: Game, from list: [Profile]? = nil) -> Profile? {
        let mine = (list ?? profiles).filter { $0.game == game }
        return mine.first { $0.uuid == selection } ?? mine.first
    }

    func newestProfile(of game: Game) -> Profile? {
        profiles.first { $0.game == game }
    }

    var newestVersions: [Game: String] {
        Dictionary(uniqueKeysWithValues: Game.allCases.compactMap { game in
            newestProfile(of: game).map { (game, $0.gameVersion) }
        })
    }

    var currentProfile: Profile? {
        profile(for: activeGame)
    }

    func rom(for game: Game) -> RomSource? {
        ((try? context.fetch(FetchDescriptor<RomSource>())) ?? []).first { $0.game == game }
    }

    func choose(_ url: URL, on pageGame: Game? = nil) async {
        let targetPage = pageGame ?? activeGame
        welcomeStates[targetPage] = .checking(url.lastPathComponent)
        crossGameNotice = nil

        let discs = DataFolder.discs
        let result = await Task.detached(priority: .userInitiated) { () async -> Result<(ROMCheck.VerifiedROM, Data?), ROMCheck.Problem> in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do throws(ROMCheck.Problem) {
                let verified = try await ROMCheck.verify(url: url, expectedGame: targetPage, discs: discs)
                let bookmark = RomSource.makeBookmark(for: url)
                return .success((verified, bookmark))
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let (verified, bookmark)):
            saveVerifiedROM(verified, bookmark: bookmark, droppedOn: targetPage)
        case .failure(let problem):
            log.post(.warning, "ROM refused: \(url.path): \(problem.logSummary)", source: "ROM")
            welcomeStates[targetPage] = .failed(problem, url.lastPathComponent)
        }
    }

    func saveVerifiedROM(_ verified: ROMCheck.VerifiedROM, bookmark: Data? = nil, droppedOn pageGame: Game) {
        let memberSuffix = verified.member.isEmpty ? "" : " (\(verified.member))"
        let headerSuffix = verified.hasCopierHeader ? " [512B SMC header stripped]" : ""
        log.post(.info, "ROM accepted for \(verified.game.displayName): \(verified.url.path)\(memberSuffix)\(headerSuffix)", source: "ROM")

        for old in (try? context.fetch(FetchDescriptor<RomSource>())) ?? [] where old.game == verified.game {
            context.delete(old)
        }
        // A .cue or .bin plays where it is, so an earlier CHD's unpacked copy has no use left.
        if verified.game.isDisc, verified.kind != .chd { DiscCheck.removeUnpacked(verified.game, in: DataFolder.discs) }
        context.insert(RomSource(rom: verified, bookmark: bookmark))
        try? context.save()

        welcomeStates[verified.game] = .ready
        if verified.game != pageGame {
            welcomeStates[pageGame] = rom(for: pageGame) != nil ? .ready : .empty
            crossGameNotice = CrossGameNotice(savedGame: verified.game, pageGame: pageGame, fileName: verified.url.lastPathComponent)
        } else {
            crossGameNotice = nil
        }
    }

    func removeROM(for game: Game) {
        for old in (try? context.fetch(FetchDescriptor<RomSource>())) ?? [] where old.game == game {
            context.delete(old)
        }
        try? context.save()
        if game.isDisc { DiscCheck.removeUnpacked(game, in: DataFolder.discs) }
        welcomeStates[game] = .empty
        if crossGameNotice?.savedGame == game || crossGameNotice?.pageGame == game {
            crossGameNotice = nil
        }
        log.post(.info, "Removed \(game.displayName) ROM source", source: "ROM")
    }

    func dismissFailedCheck(for game: Game) {
        welcomeStates[game] = rom(for: game) != nil ? .ready : .empty
    }

    func load() {
        GameLaunch.removeLeftoverDonorState(in: DataFolder.profiles, temporaryRoot: DataFolder.runROM)
        GameLaunch.removeLeftoverROMs(in: DataFolder.runROM)
        if let cached = RecipeUpdateCheck.read(from: DataFolder.recipeUpdateCache) {
            recipeUpdateCache = cached
        }
        refreshArt()
        if !Store.isOverridden {
            Task { await achievements.store.checkSignIn() }
            Task { await checkForRecipeUpdates() }
        }
        let profileCount = (try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0
        log.post(.info, "Opened the database (\(profileCount) profiles)", source: "App")
    }

    func moveDataFolder(into parent: URL) async {
        guard !isPlaying, install == nil, dataMove == nil else { return }
        dataMoveError = nil
        dataMove = (0, 0)
        let source = DataFolder.url
        let keeping = DataFolder.keeping(for: source)
        let result = await Task.detached(priority: .userInitiated) { () -> Result<URL, FolderMove.Failure> in
            let scoped = parent.startAccessingSecurityScopedResource()
            defer { if scoped { parent.stopAccessingSecurityScopedResource() } }
            return Result { () throws(FolderMove.Failure) in
                try FolderMove.move(source, into: parent, keeping: keeping) { done, total in
                    Task { @MainActor in self.dataMove = (done, total) }
                }
            }
        }.value
        switch result {
        case .success(let moved):
            log.post(.info, "Moved the data folder from \(source.path) to \(moved.path)", source: "Data")
            DataFolder.setLocation(moved)
            dataFolderMoves += 1
        case .failure(let failure):
            log.post(.error, "Failed to move data folder: \(failure)", source: "Data")
            dataMoveError = String(localized: "Couldn’t move the data folder: \(failure.localizedDescription)")
        }
        dataMove = nil
    }
}
