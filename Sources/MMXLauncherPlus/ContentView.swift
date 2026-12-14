import AppKit
import AppShellUpdates
import AppTestKit
import LogKitUI
import MMXLauncherPlusKit
import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.sidebar) {
                Section("Games") {
                    ForEach(SidebarItem.games) { item in
                        Label(item.title, systemImage: item.symbol)
                            .tag(item)
                    }
                }
                Section {
                    ForEach(SidebarItem.others) { item in
                        Label(item.title, systemImage: item.symbol)
                            .tag(item)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            switch model.sidebar ?? .x1 {
            case .x1: gameDetail(.x1)
            case .x2: gameDetail(.x2)
            case .x3: gameDetail(.x3)
            case .profiles: ProfilesPage()
            case .log: LogPage()
            }
        }
        .noInitialFocus()
        .task {
            model.load()
            SeedData.addIfRequested(model: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }

    @ViewBuilder
    private func gameDetail(_ game: Game) -> some View {
        if let install = model.install, install.game == game {
            InstallPage(state: install)
        } else {
            WelcomePage(game: game)
        }
    }
}

enum SidebarItem: String, CaseIterable, Identifiable {
    case x1 = "play-x1"
    case x2 = "play-x2"
    case x3 = "play-x3"
    case profiles
    case log

    var id: String { rawValue }

    init(_ game: Game) {
        switch game {
        case .x1: self = .x1
        case .x2: self = .x2
        case .x3: self = .x3
        }
    }

    var game: Game? {
        switch self {
        case .x1: .x1
        case .x2: .x2
        case .x3: .x3
        case .profiles, .log: nil
        }
    }

    static var games: [SidebarItem] { allCases.filter { $0.game != nil } }
    static var others: [SidebarItem] { allCases.filter { $0.game == nil } }

    var title: String {
        switch self {
        case .x1: Game.x1.displayName
        case .x2: Game.x2.displayName
        case .x3: Game.x3.displayName
        case .profiles: String(localized: "Profiles")
        case .log: String(localized: "Log")
        }
    }

    var symbol: String {
        switch self {
        case .x1: "play.fill"
        case .x2, .x3: "opticaldisc"
        case .profiles: "square.stack"
        case .log: "doc.text.magnifyingglass"
        }
    }
}

struct ProfilesPage: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Profile.installedAt, order: .reverse) private var profiles: [Profile]
    @State private var profileMessage: ProfileMessage?

    var body: some View {
        ProfilesTable(
            profiles,
            current: model.currentProfile?.uuid,
            message: $profileMessage,
            extra: .init(String(localized: "Game")) { $0.game.displayName },
            emptySymbol: SidebarItem.profiles.symbol,
            emptyMessage: String(localized: "Build Mega Man X from its page to create your first profile."),
            select: { profile in
                model.activeGame = profile.game
                model.selection = profile.uuid
            },
            play: { profile in
                model.selection = profile.uuid
                model.sidebar = SidebarItem(profile.game)
            }
        ) { _ in
            EmptyView()
        }
        .navigationTitle("Profiles")
    }
}

struct LogPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LogViewer(
            model: model.logViewer,
            options: LogViewerOptions(
                emptyTitle: String(localized: "No Activity Yet"),
                emptyMessage: String(localized: "What MMX Launcher Plus does is written here: ROM checks, builds, and each time a game starts or stops.")
            )
        )
        .navigationTitle("Log")
    }
}

extension Profile: LauncherProfile {}

enum SeedData {
    static func addIfRequested(model: AppModel) {
        guard TestRun.isSeeded() else { return }
        if model.rom(for: .x2) == nil {
            let x2URL = URL(fileURLWithPath: "/Users/Shared/ROMs/Mega Man X2 (USA).zip")
            let x2 = RomSource(
                game: .x2,
                url: x2URL,
                kind: .zip,
                member: Game.x2.romFilename,
                sha256: Game.x2.expectedSHA256,
                crc32: Game.x2.expectedCRC32,
                hasCopierHeader: true
            )
            model.context.insert(x2)
            try? model.context.save()
            model.welcomeStates[.x2] = .ready
        }
        let log = model.log
        guard log.entries.isEmpty else { return }
        log.post(.info, "Initialized MMX Launcher Plus workspace", source: "App")
        log.post(.info, "ROM accepted for Mega Man X2: /Users/Shared/ROMs/Mega Man X2 (USA).zip (mmx2.sfc) [512B SMC header stripped]", source: "ROM")
        log.post(.info, "Ready for Mega Man X (USA) (Rev 1) ROM verification", source: "ROM")
        log.post(.debug, "Donor ROM slots active for X2 (megaman-x.source.x2) and X3 (megaman-x.source.x3)", source: "Mods")
    }
}
