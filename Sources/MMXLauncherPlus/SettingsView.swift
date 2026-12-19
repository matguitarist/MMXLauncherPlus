import AppKit
import AppShellUpdates
import ControllerKit
import MMXLauncherPlusKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.settingsTab) {
            ForEach(SettingsTab.allCases) { tab in
                page(tab)
                    .tabItem { Label(tab.title, systemImage: tab.symbol) }
                    .tag(tab)
            }
        }
        .noInitialFocus()
    }

    @ViewBuilder
    private func page(_ tab: SettingsTab) -> some View {
        Form {
            switch tab {
            case .general: GeneralSettings()
            case .display: DisplaySettingsView()
            case .sound: SoundSettingsView()
            case .controls: ControlsSettingsView()
            case .appearance: AppearanceSettings()
            case .updates: UpdateSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case display
    case sound
    case controls
    case appearance
    case updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: String(localized: "General")
        case .display: String(localized: "Display")
        case .sound: String(localized: "Sound")
        case .controls: String(localized: "Controls")
        case .appearance: String(localized: "Appearance")
        case .updates: String(localized: "Updates")
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .display: "display"
        case .sound: "speaker.wave.2"
        case .controls: "gamecontroller"
        case .appearance: "paintpalette"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }
}

struct GeneralSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section("Language") {
            Picker("Language", selection: $model.language) {
                Text("System (\(AppLanguage.systemName))").tag(AppLanguage.system)
                ForEach(AppLanguage.available, id: \.self) { language in
                    Text(verbatim: language.name).tag(language)
                }
            }
            if model.language != AppLanguage.atLaunch {
                HStack {
                    Text("The new language applies after a restart.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restart Now") { AppLanguage.relaunch() }
                }
            }
        }
        GameArtSection()
        AchievementsSettingsSection()
        DataFolderSection()
        AboutSection()
    }
}

struct AboutSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            LabeledContent("MMX Launcher Plus", value: UpdateSettings.version)
            ForEach(Game.allCases) { game in
                LabeledContent(game.displayName) {
                    Text(model.newestProfile(of: game).map { String(localized: "Built \($0.gameVersion)") } ?? statusFallback(for: game))
                }
            }
            LabeledContent("Recompilations") {
                Text(verbatim: "\(Credits.recompAuthor) · \(Credits.engineGroup)")
            }
            LabeledContent("Mods & Contributors") {
                Text(verbatim: "\(Credits.saberZeroAuthor) (Saber Zero) · \(Credits.projectZeroName)")
            }
            LabeledContent("Upstream License") {
                Link(Credits.upstreamLicenseName, destination: Credits.upstreamLicenseURL)
            }
            HStack {
                Link("MegaManXSNESRecomp", destination: Credits.megaManXRecomp)
                Spacer()
                Link("snesrecomp", destination: Credits.snesrecomp)
                Spacer()
                Link("psxrecomp", destination: Credits.psxrecomp)
                Spacer()
                Link("recomp-ui", destination: Credits.recompUI)
            }
            Link("Controller icons: Universal Dynamic Input (CC0)", destination: ControllerIcons.creditURL)
        } header: {
            Text("About")
        } footer: {
            Text("MMX Launcher Plus is MIT-licensed and ships no ROMs, discs, generated C code, or copyrighted Capcom assets. The ports are licensed under PolyForm Noncommercial 1.0.0, except MegaManX4Recomp (MIT). Unofficial project, not affiliated with Capcom.")
        }
    }

    private func statusFallback(for game: Game) -> String {
        game.isPlayableInCurrentMilestone
            ? String(localized: "Not built yet")
            : String(localized: "Donor slot (M2)")
    }
}

struct DataFolderSection: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false
    @State private var size: Int64?

    var body: some View {
        let folder = DataFolder.url
        Section {
            LabeledContent("Location") {
                Text(verbatim: folder.path(percentEncoded: false).replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .truncationMode(.middle)
                    .lineLimit(1)
                    .textSelection(.enabled)
                    .help(folder.path(percentEncoded: false))
            }
            LabeledContent("Size") {
                Text(size.map { $0.formatted(.byteCount(style: .file).locale(.app)) } ?? String(localized: "Calculating…"))
            }
            if let move = model.dataMove {
                ProgressView(value: Double(move.done), total: Double(max(move.total, 1))) {
                    Text("Moving the data folder…")
                }
            }
            if DataFolder.isMissing {
                Label("The disk with the data folder isn’t connected. Connect it, then reopen MMX Launcher Plus.", systemImage: "externaldrive.badge.exclamationmark")
                    .symbolRenderingMode(.multicolor)
            }
            if let error = model.dataMoveError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
            HStack {
                Spacer()
                Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
                    .help("Show the data folder in Finder")
                    .disabled(DataFolder.isMissing)
                Button("Move…") { choosing = true }
                    .help("Move profiles, saves, and logs to another folder, such as an external drive")
                    .disabled(model.isPlaying || model.install != nil || model.dataMove != nil || DataFolder.isMissing)
            }
        } header: {
            Text("Data Folder")
        } footer: {
            Text(footer)
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            guard case .success(let parent) = result else { return }
            Task {
                await model.moveDataFolder(into: parent)
                await measure()
            }
        }
        .task(id: model.dataFolderMoves) { await measure() }
    }

    private var footer: String {
        if model.isPlaying { return String(localized: "Quit the game to move the data folder.") }
        if model.install != nil { return String(localized: "Wait for the build to finish to move the data folder.") }
        return String(localized: "Profiles with their saves and logs. Moving copies them, checks the copy, then deletes the old folder.")
    }

    private func measure() async {
        size = await Task.detached(priority: .utility) { DataFolder.size() }.value
    }
}

enum AboutCredits {
    @MainActor static func credits(versions: [Game: String]) -> [AboutPanel.Credit] {
        let built = Game.allCases.map { game in
            versions[game].map { String(localized: "\(game.displayName) built from recipe \($0)") }
                ?? String(localized: "\(game.displayName) not built yet")
        }.joined(separator: "\n")
        return [
            .text(built + "\n" + String(localized: "Static recompilations by \(Credits.recompAuthor) on \(Credits.engineGroup)/snesrecomp and psxrecomp. Saber Zero by \(Credits.saberZeroAuthor); thanks to \(Credits.projectZeroName) contributors.")),
            .links([
                ("MegaManXSNESRecomp", Credits.megaManXRecomp),
                ("snesrecomp", Credits.snesrecomp),
                ("psxrecomp", Credits.psxrecomp),
                ("libchdr", Credits.libchdr),
                (Credits.upstreamLicenseName, Credits.upstreamLicenseURL),
                ("PERMISSIONS.md", Credits.upstreamPermissionsURL),
                (ControllerIcons.creditName, ControllerIcons.creditURL),
            ]),
            .text(String(localized: "MMX Launcher Plus ships no ROMs, generated C code, or copyrighted assets. Your ROMs stay where they are.")),
        ]
    }

    @MainActor static func make(versions: [Game: String]) -> NSAttributedString {
        AboutPanel.text(credits(versions: versions))
    }

    @MainActor static func show(versions: [Game: String]) {
        AboutPanel.show(credits(versions: versions))
    }
}

struct UpdateSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section("Automatic Updates") {
            Toggle(isOn: $model.checksForUpdates) {
                Text("Check for updates automatically")
                Text(updatesNote)
            }
            .disabled(!AppUpdater.shared.isAvailable)
            LabeledContent("Version \(Self.version)") {
                Button("Check Now") { AppUpdater.shared.checkForUpdates() }
                    .disabled(!AppUpdater.shared.isAvailable)
            }
        }
        Section {
            ForEach(Game.allCases) { game in
                LabeledContent(game.displayName) {
                    Text(recipeStatus(for: game))
                        .foregroundStyle(.secondary)
                }
            }
            LabeledContent(recipeCheckedNote) {
                Button(model.checkingRecipes ? String(localized: "Checking…") : String(localized: "Check Now")) {
                    Task { await model.checkForRecipeUpdates(force: true) }
                }
                .disabled(model.checkingRecipes)
            }
            if let error = model.recipeCheckError {
                Text("Couldn’t look for updates: \(error)")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let message = model.recipeCheckMessage {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Game Versions")
        } footer: {
            Text("Looks once a day for new releases on GitHub. Updating a profile rebuilds the game from your ROM or disc and keeps your saves, settings, and mods.")
        }
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    private var updatesNote: String {
        guard AppUpdater.shared.isAvailable else { return String(localized: "Updates are off in this build.") }
        guard let last = AppUpdater.shared.lastCheck else { return String(localized: "Looks once a day for a new version on GitHub.") }
        return String(localized: "Looks once a day for a new version on GitHub. Last checked \(last.formatted(.relative(presentation: .named))).")
    }

    private func recipeStatus(for game: Game) -> String {
        guard let recipe = BuildRecipe.current(for: game) else {
            return String(localized: "Unavailable")
        }
        if let newer = model.recipeUpdateCache.snapshot(for: game)?.engine?.update(installedTag: nil, pinnedCommit: recipe.commit) {
            return String(localized: "\(recipe.release) tested · \(newer.tag) available")
        }
        return recipe.isTested ? String(localized: "\(recipe.release) tested") : recipe.release
    }

    private var recipeCheckedNote: String {
        guard let last = model.recipeUpdateCache.lastCheckedAt else {
            return String(localized: "Not checked yet")
        }
        return String(localized: "Last checked \(last.formatted(.relative(presentation: .named).locale(.app)))")
    }
}
