import AppKit
import AppShellUpdates
import AppTestKit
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
//   APP_SEED=1 MMXLauncherPlus           with APP_STORE: sample log lines for snapshots
//   MMXLauncherPlus --selftest           run the self-test on a /tmp store and quit with 0 or 1
//   APP_ACCENT=<id> MMXLauncherPlus      run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 MMXLauncherPlus           draw the 4 pt grid and layout probes over the window

@main
struct MMXLauncherPlusApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel(container: Store.makeContainer())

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
                    model.showChooser = true
                }
                .keyboardShortcut("o")
                .disabled(model.isCheckingROM)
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
            }
        }

        Settings {
            SettingsView()
                .environment(model)
                .themed()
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
                if let notice = crossGameNotice, notice.pageGame != game {
                    crossGameNotice = nil
                }
            }
        }
    }
    var activeGame: Game = .x1
    var settingsTab: SettingsTab = .general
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
    var install: InstallState?
    var installTask: Task<Void, Never>?
    var buildCancel: Shell.CancelFlag?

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

    func newestProfile(of game: Game) -> Profile? {
        profiles.first { $0.game == game }
    }

    var newestVersions: [Game: String] {
        Dictionary(uniqueKeysWithValues: Game.allCases.compactMap { game in
            newestProfile(of: game).map { (game, $0.gameVersion) }
        })
    }

    var currentProfile: Profile? {
        let mine = profiles.filter { $0.game == activeGame }
        return mine.first { $0.uuid == selection } ?? mine.first
    }

    func rom(for game: Game) -> RomSource? {
        ((try? context.fetch(FetchDescriptor<RomSource>())) ?? []).first { $0.game == game }
    }

    func choose(_ url: URL, on pageGame: Game? = nil) async {
        let targetPage = pageGame ?? activeGame
        welcomeStates[targetPage] = .checking(url.lastPathComponent)
        crossGameNotice = nil

        let result = await Task.detached(priority: .userInitiated) { () async -> Result<(ROMCheck.VerifiedROM, Data?), ROMCheck.Problem> in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do throws(ROMCheck.Problem) {
                let verified = try await ROMCheck.verify(url: url, expectedGame: targetPage)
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
        TemporaryROM.removeLeftovers(in: DataFolder.runROM)
        let profileCount = (try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0
        log.post(.info, "Opened the database (\(profileCount) profiles)", source: "App")
    }
}
