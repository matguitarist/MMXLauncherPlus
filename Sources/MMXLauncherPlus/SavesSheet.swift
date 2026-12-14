import AppKit
import AppShellUpdates
import MMXLauncherPlusKit
import SwiftUI

extension DataFolder {
    static func backups(for profile: UUID) -> URL {
        url.appending(path: "Backups/\(profile.uuidString)", directoryHint: .isDirectory)
    }
}

extension SaveBackup.Failure {
    var message: String {
        switch self {
        case .noSaves:
            String(localized: "This profile has no saves yet. Play and save once, then back up.")
        case .notABackup:
            String(localized: "This zip has no Mega Man X save in it.")
        case .failed(let reason):
            String(localized: "Unable to finish: \(reason)")
        }
    }
}

extension AppModel {
    static let maxRetainedBackups = 20

    func startBackup(_ profile: Profile) {
        backupsFor = profile
        Task { _ = await backUpSaves(profile) }
    }

    @discardableResult
    func backUpSaves(_ profile: Profile, label: String? = nil, keep: Int = AppModel.maxRetainedBackups) async -> URL? {
        guard !backingUp else { return nil }
        backingUp = true
        defer { backingUp = false }
        backupError = nil
        backupMessage = nil

        let gameFolder = profile.gameFolder
        let folder = DataFolder.backups(for: profile.uuid)
        let name = profile.name
        let result = await Task.detached(priority: .userInitiated) { () async -> Result<URL, SaveBackup.Failure> in
            do throws(SaveBackup.Failure) {
                let zip = try await ProfileBuilder.backupSaves(
                    gameFolder: gameFolder,
                    into: folder,
                    profileName: name,
                    label: label,
                    keep: keep
                )
                return .success(zip)
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success(let zip):
            log.post(.info, "Backed up the saves of \(name) to \(zip.path)", source: "Backups")
            if label == nil {
                backupMessage = String(localized: "Backed up as \(zip.deletingPathExtension().lastPathComponent).")
            }
            return zip
        case .failure(let failure):
            log.post(.error, "Back up \(name): \(failure)", source: "Backups")
            backupError = failure.message
            return nil
        }
    }

    @discardableResult
    func restoreSaves(_ profile: Profile, from zip: URL) async -> Bool {
        guard game?.profileID != profile.uuid, !backingUp else { return false }
        let gameFolder = profile.gameFolder
        let hasSaves = ProfileBuilder.hasSaves(in: gameFolder)
        if hasSaves, await backUpSaves(profile, label: String(localized: "before restore")) == nil {
            return false
        }

        backingUp = true
        defer { backingUp = false }
        backupError = nil
        backupMessage = nil

        let scoped = zip.startAccessingSecurityScopedResource()
        defer { if scoped { zip.stopAccessingSecurityScopedResource() } }

        let result = await Task.detached(priority: .userInitiated) { () async -> Result<Void, SaveBackup.Failure> in
            do throws(SaveBackup.Failure) {
                try await ProfileBuilder.restoreSaves(zip, intoGame: gameFolder)
                return .success(())
            } catch {
                return .failure(error)
            }
        }.value

        switch result {
        case .success:
            log.post(.info, "Restored the saves of \(profile.name) from \(zip.path)", source: "Backups")
            backupMessage = hasSaves
                ? String(localized: "Restored \(zip.deletingPathExtension().lastPathComponent). The saves from before are in the list, marked “before restore”.")
                : String(localized: "Restored \(zip.deletingPathExtension().lastPathComponent).")
            return true
        case .failure(let failure):
            log.post(.error, "Restore \(profile.name) from \(zip.lastPathComponent): \(failure)", source: "Backups")
            backupError = failure.message
            return false
        }
    }
}

/// Dated save backups for one profile (`mmx-password.srm` and `saves/`), using `LauncherKitUI.SaveBackupsSheet`.
struct SavesSheet: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    private var playingThis: Bool { model.game?.profileID == profile.uuid }

    var body: some View {
        SaveBackupsSheet(
            profileName: profile.name,
            folder: DataFolder.backups(for: profile.uuid),
            layout: .mmx,
            isPlaying: playingThis,
            isBusy: model.backingUp,
            message: model.backupMessage,
            error: model.backupError,
            emptyMessage: String(localized: "Back up this profile’s password saves and save states to keep a copy you can restore."),
            backUp: { await model.backUpSaves(profile) },
            restore: { await model.restoreSaves(profile, from: $0) }
        )
    }
}
