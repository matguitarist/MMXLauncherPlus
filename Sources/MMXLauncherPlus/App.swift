import AppKit
import AppShellUpdates
import AppTestKit
import LogKit
import LogKitUI
import MMXLauncherPlusKit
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
        didSet { if let game = sidebar?.game { activeGame = game } }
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

    var selection: UUID?

    init(container: ModelContainer) {
        self.container = container
        logViewer = LogViewerModel(store: Store.log)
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

    func load() {
        let profileCount = (try? context.fetchCount(FetchDescriptor<Profile>())) ?? 0
        log.post(.info, "Opened the database (\(profileCount) profiles)", source: "App")
    }
}
