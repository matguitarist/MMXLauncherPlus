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
            case .x1: GamePlaceholderPage(game: .x1)
            case .x2: GamePlaceholderPage(game: .x2)
            case .x3: GamePlaceholderPage(game: .x3)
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

struct GamePlaceholderPage: View {
    @Environment(AppModel.self) private var model
    let game: Game

    var body: some View {
        let rom = model.rom(for: game)
        VStack(spacing: Space.xxl) {
            VStack(alignment: .leading, spacing: Space.lg) {
                PageHeader(
                    symbol: game.isPlayableInCurrentMilestone ? "play.fill" : "opticaldisc",
                    title: game.displayName,
                    summary: game.romTitle
                ) {
                    Tag(
                        text: statusLabel,
                        symbol: game.isPlayableInCurrentMilestone ? "checkmark.seal" : "puzzlepiece.extension",
                        style: game.isPlayableInCurrentMilestone ? Palette.accentText : nil
                    )
                    Tag(text: game.mapping.rawValue, symbol: "memorychip")
                    Tag(text: String(localized: "CRC32 \(game.expectedCRC32Hex)"), symbol: "number")
                }
                .gridProbe("game-header", area: "game-page", edge: "leading")

                Divider()
                    .gridProbe("game-divider", area: "game-page", edge: "leading")

                ContentUnavailableView {
                    Label(placeholderTitle, systemImage: placeholderSymbol)
                } description: {
                    Text(placeholderDescription(hasROM: rom != nil))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, Space.lg)
                .gridProbe("game-placeholder", area: "game-page", edge: "leading")

                HStack(spacing: Space.sm) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(romSummary(rom: rom))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(Space.md)
                .cardBackground(Radius.banner)
                .gridProbe("game-footer", area: "game-page", edge: "leading")
            }
            .padding(Space.xl)
            .frame(width: 600)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.separator, lineWidth: 1))
            .gridArea("game-page")
        }
        .padding(Space.section)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle(game.displayName)
    }

    private var statusLabel: String {
        game.isPlayableInCurrentMilestone
            ? String(localized: "Playable in Milestone 1")
            : String(localized: "Donor ROM Slot (Playable in M2)")
    }

    private var placeholderTitle: String {
        switch game {
        case .x1:
            String(localized: "Play \(game.displayName) on This Mac")
        case .x2, .x3:
            String(localized: "\(game.displayName) Donor ROM Slot")
        }
    }

    private var placeholderSymbol: String {
        game.isPlayableInCurrentMilestone ? "gamecontroller" : "tray.and.arrow.down"
    }

    private func placeholderDescription(hasROM: Bool) -> String {
        switch game {
        case .x1:
            return String(localized: "MMX Launcher Plus builds \(game.executableName) locally from your own \(game.romFilename) ROM, keeping config.ini, mmx-password.srm, save states, and mods isolated per profile.")
        case .x2:
            return String(localized: "Verify your \(game.romTitle) ROM here in Milestone 1 to wire \(game.sharedResourceKey ?? "") into Mega Man X mods (X2 Weapons and X2 Armor). Building and playing \(game.displayName) arrives in Milestone 2.")
        case .x3:
            return String(localized: "Verify your \(game.romTitle) ROM here in Milestone 1 to wire \(game.sharedResourceKey ?? "") into Mega Man X mods (Zero, Saber Zero, Co-op, X3 Weapons, and X3 Armor). Building and playing \(game.displayName) arrives in Milestone 2.")
        }
    }

    private func romSummary(rom: RomSource?) -> String {
        if let rom {
            return String(localized: "ROM recorded: \(rom.name)")
        }
        return String(localized: "Expected unheadered ROM: \(game.romFilename) (\(game.romTitle)). Your ROM stays where it is and is never copied permanently.")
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
        let log = model.log
        guard log.entries.isEmpty else { return }
        log.post(.info, "Initialized MMX Launcher Plus workspace", source: "App")
        log.post(.info, "Ready for Mega Man X (USA) (Rev 1) ROM verification", source: "ROM")
        log.post(.debug, "Donor ROM slots active for X2 (megaman-x.source.x2) and X3 (megaman-x.source.x3)", source: "Mods")
    }
}
