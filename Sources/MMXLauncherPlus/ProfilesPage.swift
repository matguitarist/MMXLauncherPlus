import AppKit
import MMXLauncherPlusKit
import SwiftData
import SwiftUI

extension DataFolder {
    static var keptSaves: URL { url.appending(path: "Kept Saves", directoryHint: .isDirectory) }
}

extension AppModel {
    func isBusy(_ profile: Profile) -> Bool {
        install != nil || game?.profileID == profile.uuid
    }

    func rename(_ profile: Profile, to name: String) {
        let clean = ProfileName.clean(name, fallback: profile.game.displayName)
        guard clean != profile.name else { return }
        log.post(.info, "Renamed \(profile.name) to \(clean)", source: "Profiles")
        profile.name = clean
        try? context.save()
    }

    func startDuplicate(_ profile: Profile) {
        Task { _ = await duplicate(profile) }
    }

    @discardableResult
    func duplicate(_ profile: Profile) async -> Profile? {
        guard !duplicating, !isBusy(profile) else { return nil }
        duplicating = true
        defer { duplicating = false }
        profileMessage = nil

        let uuid = UUID()
        let from = profile.folder
        let to = DataFolder.profiles.appending(path: uuid.uuidString, directoryHint: .isDirectory)
        let failure = await Task.detached(priority: .userInitiated) { () -> String? in
            do {
                try ProfileBuilder.duplicate(from: from, to: to)
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value

        if let failure {
            log.post(.error, "Unable to duplicate \(profile.name): \(failure)", source: "Profiles")
            profileMessage = .failed(String(localized: "Unable to duplicate \(profile.name). \(failure)"))
            return nil
        }

        let copy = Profile(
            name: ProfileName.copy(of: profile.name, existing: profiles.map(\.name), suffix: String(localized: "Copy")),
            gameVersion: profile.gameVersion,
            game: profile.game
        )
        copy.uuid = uuid
        context.insert(copy)
        try? context.save()
        selection = uuid
        forceWelcome = false
        log.post(.info, "Duplicated \(profile.name) as \(copy.name)", source: "Profiles")
        return copy
    }

    func reveal(_ profile: Profile) {
        NSWorkspace.shared.activateFileViewerSelecting([profile.folder])
    }

    func delete(_ profile: Profile, keepSaves: Bool) async {
        guard !isBusy(profile) else { return }
        profileMessage = nil

        let name = profile.name
        let profileFolder = profile.folder
        let backupsFolder = DataFolder.backups(for: profile.uuid)
        let logFolder = GameRunner.logFolder(for: profile)
        let keptRoot = DataFolder.keptSaves

        do {
            let kept = try await Task.detached(priority: .userInitiated) {
                try await ProfileBuilder.delete(
                    profileDir: profileFolder,
                    keepSaves: keepSaves,
                    keptSavesRoot: keptRoot,
                    profileName: name,
                    backupsDir: backupsFolder,
                    logDir: logFolder
                )
            }.value
            if let kept {
                profileMessage = .kept(name: name, folder: kept)
            }
        } catch {
            log.post(.error, "Unable to keep the saves of \(name): \(error.localizedDescription)", source: "Profiles")
            profileMessage = .failed(String(localized: "Unable to keep the saves of \(name). Nothing was deleted."))
            return
        }

        if lastGameFailure?.profile == profile.uuid {
            lastGameFailure = nil
        }
        log.post(.info, keepSaves ? "Deleted \(name), saves kept" : "Deleted \(name) and its saves", source: "Profiles")

        let wasSelected = currentProfile?.uuid == profile.uuid
        context.delete(profile)
        try? context.save()
        if wasSelected {
            selection = currentProfile?.uuid
        }
    }
}

/// Every profile with its game, recipe version, and play stats in `LauncherKitUI.ProfilesTable`.
struct ProfilesPage: View {
    @Environment(AppModel.self) private var model
    @Query(sort: \Profile.installedAt, order: .reverse) private var profiles: [Profile]

    var body: some View {
        @Bindable var model = model
        ProfilesTable(
            profiles,
            current: model.currentProfile?.uuid,
            message: $model.profileMessage,
            extra: .init(String(localized: "Game")) { $0.game.displayName },
            emptySymbol: SidebarItem.profiles.symbol,
            emptyMessage: String(localized: "Build Mega Man X from its page to create your first profile."),
            select: { profile in
                model.activeGame = profile.game
                model.selection = profile.uuid
            },
            play: { profile in
                model.selection = profile.uuid
                model.forceWelcome = false
                model.sidebar = SidebarItem(profile.game)
            }
        ) { profile in
            ProfileActions(profile: profile)
        }
        .toolbar {
            ToolbarItem {
                Button("New Profile", systemImage: "plus") {
                    model.sidebar = .x1
                    model.startInstall(for: .x1)
                }
                .disabled(model.rom(for: .x1) == nil || model.install != nil || model.isPlaying)
                .help(
                    model.rom(for: .x1) == nil
                        ? String(localized: "Choose a verified Mega Man X ROM first")
                        : String(localized: "Build a new Mega Man X profile")
                )
            }
        }
    }
}

struct ProfileActions: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        let busy = model.isBusy(profile)
        let canRebuild = !busy && !model.isPlaying
            && BuildRecipe.current(for: profile.game) != nil
            && model.rom(for: profile.game) != nil
        Button("Rename…") { model.renameTarget = profile }
        Button("Duplicate") { model.startDuplicate(profile) }
            .disabled(busy || model.duplicating)
        Button("Show in Finder") { model.reveal(profile) }
        Button("Rebuild") {
            model.selection = profile.uuid
            model.forceWelcome = false
            model.sidebar = SidebarItem(profile.game)
            model.startInstall(for: profile.game, rebuilding: profile)
        }
        .disabled(!canRebuild)
        Divider()
        Button("Back Up Saves") { model.startBackup(profile) }
            .disabled(model.backingUp)
        Button("Save Backups…") { model.backupsFor = profile }
        Divider()
        Button("Delete…", role: .destructive) { model.deleteTarget = profile }
            .disabled(busy)
    }
}

/// Shared Saves sheet and LauncherKitUI Rename/Delete dialogs for the menu bar and Profiles page.
struct ProfileDialogs: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        @Bindable var model = model
        return content
            .sheet(item: $model.backupsFor, onDismiss: { model.backupMessage = nil; model.backupError = nil }) { profile in
                SavesSheet(profile: profile)
            }
            .profileDialogs(
                rename: $model.renameTarget,
                delete: $model.deleteTarget,
                onRename: { model.rename($0, to: $1) },
                onDelete: { profile, keepSaves in
                    Task { await model.delete(profile, keepSaves: keepSaves) }
                }
            )
    }
}

