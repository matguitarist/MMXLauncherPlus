import AchievementsKitUI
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
            case .x1: PlayPage(game: .x1)
            case .x2: PlayPage(game: .x2)
            case .x3: PlayPage(game: .x3)
            case .x4: PlayPage(game: .x4)
            case .x5: PlayPage(game: .x5)
            case .x6: PlayPage(game: .x6)
            case .profiles: ProfilesPage()
            case .log: LogPage()
            }
        }
        .noInitialFocus()
        .modifier(ProfileDialogs())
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
    case x4 = "play-x4"
    case x5 = "play-x5"
    case x6 = "play-x6"
    case profiles
    case log

    var id: String { rawValue }

    init(_ game: Game) {
        switch game {
        case .x1: self = .x1
        case .x2: self = .x2
        case .x3: self = .x3
        case .x4: self = .x4
        case .x5: self = .x5
        case .x6: self = .x6
        }
    }

    var game: Game? {
        switch self {
        case .x1: .x1
        case .x2: .x2
        case .x3: .x3
        case .x4: .x4
        case .x5: .x5
        case .x6: .x6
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
        case .x4: Game.x4.displayName
        case .x5: Game.x5.displayName
        case .x6: Game.x6.displayName
        case .profiles: String(localized: "Profiles")
        case .log: String(localized: "Log")
        }
    }

    var symbol: String {
        switch self {
        case .x1, .x2, .x3, .x4, .x5, .x6: "play.fill"
        case .profiles: "square.stack"
        case .log: "doc.text.magnifyingglass"
        }
    }
}

struct PlayPage: View {
    @Environment(AppModel.self) private var model
    let game: Game
    @Query(sort: \Profile.installedAt, order: .reverse) private var allProfiles: [Profile]

    private var gameProfiles: [Profile] {
        allProfiles.filter { $0.game == game }
    }

    var body: some View {
        @Bindable var model = model
        Group {
            if let install = model.install, install.game == game {
                InstallPage(state: install)
            } else if !model.forceWelcome,
                      game.isPlayableInCurrentMilestone,
                      let profile = model.profile(for: game, from: gameProfiles) {
                ProfileSummary(profile: profile, profiles: gameProfiles)
            } else {
                WelcomePage(game: game)
            }
        }
        .fileImporter(isPresented: $model.showChooser, allowedContentTypes: game.isDisc ? WelcomePage.discTypes : WelcomePage.romTypes) { result in
            if case .success(let url) = result {
                Task { await model.choose(url, on: game) }
            }
        }
    }
}

struct ScrollsWhenTall: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Full Play page for a built profile: profile picker, Play/Stop, stats, Rebuild, Save Backups, Game Log, and crash banner.
struct ProfileSummary: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    let profiles: [Profile]

    var body: some View {
        @Bindable var model = model
        let canRebuild = !model.isPlaying && model.install == nil
            && BuildRecipe.current(for: profile.game) != nil
            && model.rom(for: profile.game) != nil
        let hasLog = model.latestGameLog(for: profile) != nil || model.lastGameFailure?.profile == profile.uuid
        let art = model.showsArt ? (model.gameArt[profile.game] ?? GameArt()) : GameArt()

        VStack(spacing: Space.xxl) {
            VStack(spacing: Space.sm) {
                if let logo = art.logo {
                    ArtImage(url: logo, maxPixels: 640)
                        .frame(maxWidth: 320, maxHeight: 112)
                        .accessibilityLabel(profile.name)
                } else {
                    Text(profile.name)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                }

                Text("\(profile.game.executableName) · \(profile.versionLabel)")
                    .foregroundStyle(.secondary)

                HStack(spacing: Space.sm) {
                    Text("Profile")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Picker(
                        "Profile",
                        selection: Binding(
                            get: { profile.uuid },
                            set: { model.selection = $0 }
                        )
                    ) {
                        ForEach(profiles, id: \.uuid) { item in
                            Text(item.name).tag(item.uuid)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.top, Space.xs)
            }

            playControls

            VStack(spacing: Space.md) {
                Text(PlayStats.summary(lastPlayed: profile.lastPlayedAt, playTime: profile.playTime))
                    .font(.callout)
                    .foregroundStyle(.secondary)

                profileActions(canRebuild: canRebuild, hasLog: hasLog)
                profileExtras(art: art)
            }
        }
        .padding(Space.section)
        .modifier(ScrollsWhenTall())
        .background {
            if let backdrop = art.backdrop {
                ArtBackdrop(url: backdrop)
            }
        }
        .navigationTitle(profile.game.displayName)
        .confirmationDialog("Stop the game?", isPresented: $model.confirmStop) {
            Button("Stop", role: .destructive) { model.stopGame() }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text(profile.game.isDisc
                ? String(localized: "Progress since your last memory card save is lost.")
                : String(localized: "Progress since your last password save or save state is lost."))
        }
        .sheet(item: $model.logSheet) { item in
            GameLogSheet(log: item.log, profileName: item.profileName, parser: GameReport.parser)
        }
        .sheet(item: $model.modsFor) { profile in
            ModsSheet(profile: profile)
        }
        .onChange(of: model.lastGameFailure) { _, failure in
            if failure != nil {
                AccessibilityNotification.Announcement(String(localized: "The game stopped unexpectedly")).post()
            }
        }
        .onChange(of: model.playFailure) { _, failure in
            if let failure {
                AccessibilityNotification.Announcement(failure.message).post()
            }
        }
    }

    @ViewBuilder
    private func profileActions(canRebuild: Bool, hasLog: Bool) -> some View {
        HStack(spacing: Space.md) {
            Button("Rebuild", systemImage: "arrow.triangle.2.circlepath") {
                model.startInstall(for: profile.game, rebuilding: profile)
            }
            .disabled(!canRebuild)
            .help(
                model.rom(for: profile.game) == nil
                    ? (profile.game.isDisc ? String(localized: "Choose a verified disc first") : String(localized: "Choose a verified ROM first"))
                    : profile.game.isDisc
                    ? String(localized: "Rebuild this profile in place while keeping its memory cards, settings, and mods")
                    : String(localized: "Rebuild this profile in place while keeping saves, config.ini, and mods")
            )

            if profile.game.isDisc {
                GameMenuButton(profile: profile)
            } else {
                Button("Mods…", systemImage: "puzzlepiece.extension") {
                    model.modsFor = profile
                }
                .help("Configure preloaded mods for this profile")
            }

            Button("Save Backups…", systemImage: "archivebox") {
                model.backupsFor = profile
            }
            .help(profile.game.isDisc
                ? String(localized: "Back up or restore this profile’s memory cards (⇧⌘B)")
                : String(localized: "Back up or restore mmx-password.srm and save states (⇧⌘B)"))

            Button("Game Log…", systemImage: "doc.text") {
                model.showGameLog(for: profile)
            }
            .disabled(!hasLog)
            .help("Inspect the game’s stdout/stderr log from the last run")
        }
    }

    @ViewBuilder
    private func profileExtras(art: GameArt) -> some View {
        if !model.isPlaying {
            ProfileUpdateBanner(profile: profile)
        }

        if profile.game == .x1 {
            DonorROMStatusBar(
                x2ROM: model.rom(for: .x2),
                x3ROM: model.rom(for: .x3),
                centered: true
            ) { target in
                model.sidebar = SidebarItem(target)
            }
        }

        if let failure = model.lastGameFailure, failure.profile == profile.uuid, !model.isPlaying {
            FailureBanner(failure: failure, profile: profile)
        }

        if let failure = model.playFailure, !model.isPlaying {
            Label(failure.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
            if failure.needsROM {
                Button("Choose…") {
                    model.forceWelcome = true
                    model.showChooser = true
                }
            }
        }

        if !profile.game.retroAchievementsHash.isEmpty {
            AchievementsSummaryRow(
                library: model.achievements,
                key: profile.game,
                words: AchievementsLibrary<Game>.words(profile.game),
                appearance: AchievementsLibrary<Game>.appearance
            )
        }

        HStack(spacing: Space.lg) {
            if let manual = art.manual {
                Button("Manual") {
                    NSWorkspace.shared.open(manual)
                }
            }
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([profile.gameFolder])
            }
            Button(profile.game.isDisc ? String(localized: "Disc Setup") : String(localized: "ROM Setup")) {
                model.forceWelcome = true
            }
        }
        .buttonStyle(.borderless)

        UpdateCheckStatus(
            isChecking: model.checkingRecipes,
            error: model.recipeCheckError,
            lastChecked: model.recipeUpdateCache.snapshot(for: profile.game)?.engine?.checkedAt,
            updateAvailable: model.hasUpdate(for: profile)
        )
    }

    @ViewBuilder var playControls: some View {
        if let startedAt = model.playStartedAt {
            VStack(spacing: Space.sm) {
                HStack(spacing: Space.md) {
                    Button("Playing…", systemImage: "gamecontroller.fill") {}
                        .buttonStyle(.borderedProminent)
                        .controlSize(.extraLarge)
                        .disabled(true)

                    Button("Stop") { model.confirmStop = true }
                        .controlSize(.extraLarge)
                        .help("Stop the game (⌘.)")
                }

                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    Text(PlayStats.clock(context.date.timeIntervalSince(startedAt)))
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Playing for \(PlayStats.playTime(context.date.timeIntervalSince(startedAt)))"))
                }
            }
        } else {
            Button("Play", systemImage: "play.fill") {
                Task { await model.play() }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
            .help("Start \(profile.game.displayName) (⌘R)")
        }
    }
}

/// Opens a PlayStation port's own menu, the only place its display, sound, controls, mods and memory cards are set.
struct GameMenuButton: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        Button("Game Menu…", systemImage: "slider.horizontal.3") {
            model.activeGame = profile.game
            model.selection = profile.uuid
            Task { await model.play(menu: true) }
        }
        .disabled(model.isPlaying || model.install != nil || model.rom(for: profile.game) == nil)
        .help("Open the game’s own menu to change its display, sound, controls, mods, and memory cards")
    }
}

struct FailureBanner: View {
    @Environment(AppModel.self) private var model
    let failure: GameFailure
    let profile: Profile

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Label {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("The game stopped unexpectedly")
                        .font(.headline)
                    Text(
                        failure.newCrashFiles.isEmpty
                            ? String(localized: "It quit with code \(failure.status).")
                            : String(localized: "It quit with code \(failure.status) and left a crash report.")
                    )
                    .foregroundStyle(.secondary)
                    if let error = model.reportError {
                        Text(error).foregroundStyle(.orange)
                    }
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
            .gridProbe("failure-summary", area: "failure-banner", edge: "leading")

            HStack(spacing: Space.md) {
                Button("View Log") {
                    model.showGameLog(for: profile)
                }
                .help("Read what the game wrote before it stopped")

                Button("Export Problem Report") {
                    Task { await model.reportProblem() }
                }
                .help("Save logs, config.ini, and crash diagnostics to a zip without your ROM")
            }
            .gridProbe("failure-actions", area: "failure-banner", edge: "leading")
        }
        .padding(Space.lg)
        .frame(width: 480, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.separator, lineWidth: 1))
        .gridArea("failure-banner", inset: Space.lg)
        .accessibilityElement(children: .contain)
    }
}

enum PlayStats {
    static func summary(lastPlayed: Date?, playTime: Double) -> String {
        guard let lastPlayed else { return String(localized: "Never played") }
        let when = lastPlayed.formatted(.relative(presentation: .named).locale(.app))
        return String(localized: "Last played \(when) · \(Self.playTime(playTime)) in total")
    }

    static func lastPlayed(_ date: Date?) -> String {
        date.map { $0.formatted(.relative(presentation: .named).locale(.app)) } ?? String(localized: "Never")
    }

    static func playTime(_ seconds: Double) -> String {
        seconds < 60
            ? String(localized: "less than a minute")
            : Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(.app))
    }

    static func clock(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: .hourMinuteSecond))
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

extension Profile: nonisolated Identifiable {}
extension Profile: LauncherProfile {}

enum SeedData {
    /// GitHub has two releases newer than the pinned Mega Man X, as samples for the self-test and the snapshots.
    static func offerEngineUpdate(model: AppModel) {
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        model.recipeUpdateCache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x1, recipeVersion: BuildRecipe.x1.version, pinnedCommit: BuildRecipe.x1.commit,
            engine: EngineUpdateState(
                pinnedCommit: BuildRecipe.x1.commit,
                update: EngineUpdate(tag: "v2.4.21", commit: String(repeating: "c", count: 40), published: day),
                releases: [
                    VersionChanges(tag: "v2.4.21", published: day, notes: "## Controls\n- Sample change to a control.\n- Another sample change."),
                    VersionChanges(tag: "v2.4.20", published: day.addingTimeInterval(-86_400), notes: "- Sample fix to the display."),
                    VersionChanges(tag: BuildRecipe.x1.release, notes: "- Already installed."),
                ]
            )
        ))
    }

    static func addIfRequested(model: AppModel) {
        guard TestRun.isSeeded() else { return }

        if model.rom(for: .x1) == nil {
            let x1URL = URL(fileURLWithPath: "/Users/Shared/ROMs/Mega Man X (USA) (Rev 1).sfc")
            model.context.insert(
                RomSource(
                    game: .x1,
                    url: x1URL,
                    kind: .file,
                    sha256: Game.x1.expectedSHA256,
                    crc32: Game.x1.expectedCRC32,
                    hasCopierHeader: false
                )
            )
            model.welcomeStates[.x1] = .ready
        }

        if model.rom(for: .x2) == nil {
            let x2URL = URL(fileURLWithPath: "/Users/Shared/ROMs/Mega Man X2 (USA).zip")
            model.context.insert(
                RomSource(
                    game: .x2,
                    url: x2URL,
                    kind: .zip,
                    member: Game.x2.romFilename,
                    sha256: Game.x2.expectedSHA256,
                    crc32: Game.x2.expectedCRC32,
                    hasCopierHeader: true
                )
            )
            model.welcomeStates[.x2] = .ready
        }

        if !model.profiles.contains(where: { $0.game == .x1 }) {
            let main = Profile(name: "Mega Man X", gameVersion: BuildRecipe.x1.version, game: .x1)
            main.installedAt = Date(timeIntervalSince1970: 1_795_200_000)
            main.lastPlayedAt = Date.now.addingTimeInterval(-2 * 3600)
            main.playTime = 8040
            model.context.insert(main)
            seedProfileFiles(for: main)
            _ = seedGameLog(for: main)

            let zero = Profile(name: "Saber Zero Run", gameVersion: BuildRecipe.x1.version, game: .x1)
            zero.installedAt = Date(timeIntervalSince1970: 1_794_600_000)
            zero.lastPlayedAt = Date.now.addingTimeInterval(-3 * 86400)
            zero.playTime = 2460
            model.context.insert(zero)
            seedProfileFiles(for: zero)

            model.selection = main.uuid
        }
        if model.rom(for: .x4) == nil {
            model.context.insert(
                RomSource(
                    game: .x4,
                    url: URL(fileURLWithPath: "/Users/Shared/ROMs/Mega Man X4 (USA).chd"),
                    kind: .chd,
                    sha256: Game.x4.expectedSHA256
                )
            )
            model.welcomeStates[.x4] = .ready
            let x4 = Profile(name: "Mega Man X4", gameVersion: BuildRecipe.x4.version, game: .x4)
            x4.installedAt = Date(timeIntervalSince1970: 1_794_000_000)
            x4.lastPlayedAt = Date.now.addingTimeInterval(-6 * 86400)
            x4.playTime = 5400
            model.context.insert(x4)
            seedProfileFiles(for: x4)
            model.context.insert(
                RomSource(
                    game: .x5,
                    url: URL(fileURLWithPath: "/Users/Shared/ROMs/Mega Man X5 (USA).cue"),
                    kind: .cue,
                    sha256: Game.x5.expectedSHA256
                )
            )
            model.welcomeStates[.x5] = .ready
        }
        try? model.context.save()

        let log = model.log
        guard log.entries.isEmpty else { return }
        log.post(.info, "Initialized MMX Launcher Plus workspace", source: "App")
        log.post(.info, "ROM accepted for Mega Man X: /Users/Shared/ROMs/Mega Man X (USA) (Rev 1).sfc", source: "ROM")
        log.post(.info, "ROM accepted for Mega Man X2: /Users/Shared/ROMs/Mega Man X2 (USA).zip (mmx2.sfc) [512B SMC header stripped]", source: "ROM")
        log.post(.info, "Mega Man X \(BuildRecipe.x1.version) is ready in Profiles", source: "Build")
        log.post(.info, "Started Mega Man X (\(BuildRecipe.x1.version))", source: "Play")
        log.post(.debug, "Donor ROM slots active for X2 (megaman-x.source.x2) and X3 (megaman-x.source.x3)", source: "Mods")
    }

    static func seedProfileFiles(for profile: Profile) {
        let fm = FileManager.default
        let game = profile.gameFolder
        try? fm.createDirectory(at: profile.savesFolder, withIntermediateDirectories: true)
        try? fm.createDirectory(at: game.appending(path: "mods/preloaded", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try? fm.createDirectory(at: game.appending(path: "assets", directoryHint: .isDirectory), withIntermediateDirectories: true)

        let exec = profile.executable
        if !fm.fileExists(atPath: exec.path) {
            try? Data("#!/bin/sh\nexit 0\n".utf8).write(to: exec)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: exec.path)
        }
        if profile.game.isDisc {
            try? Data(repeating: 0, count: 131_072).write(to: profile.savesFolder.appending(path: "card1.mcd"))
            return
        }
        let config = game.appending(path: "config.ini")
        if !fm.fileExists(atPath: config.path) {
            var seeded = GameSettings()
            seeded.skipLauncher = true
            seeded.widescreen = true
            seeded.displayAspect = .sixteenNine
            try? seeded.save(to: config)
        }
        let srm = profile.passwordSaveFile
        if !fm.fileExists(atPath: srm.path) {
            try? Data(repeating: 0x5A, count: 4096).write(to: srm)
        }
        let slot = profile.savesFolder.appending(path: "slot0.state")
        if !fm.fileExists(atPath: slot.path) {
            try? Data(repeating: 0x1E, count: 1024).write(to: slot)
        }
    }

    @discardableResult
    static func seedGameLog(for profile: Profile? = nil) -> URL {
        let folder = profile.map(GameRunner.logFolder(for:))
            ?? DataFolder.logs.appending(path: "seed", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "2026-12-12T20-15-00.log")
        if !FileManager.default.fileExists(atPath: file.path) {
            try? """
            [mmx] session pid=4218; console=off
            [host +0.000s] host_report: MegaManXSNESRecomp \(BuildRecipe.x1.version)
            [host +0.003s] config parsed: SkipLauncher=1 scale=3 fullscreen=0 audio=1
            [host +0.019s] rom resolved: mmx.sfc (USA Rev 1)
            [host +0.044s] SDL3 init ok: video=cocoa audio=coreaudio
            [mods] password-save: loaded mmx-password.srm
            [mods] preloaded: 18 packages indexed
            [host +0.071s] entering main loop
            [host +412.205s] warning: controller disconnected
            [host +418.902s] error: audio device lost

            """.write(to: file, atomically: true, encoding: .utf8)
        }
        return file
    }
}
