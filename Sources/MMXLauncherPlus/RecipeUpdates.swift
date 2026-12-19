import DownloadKit
import Foundation
import LauncherKitUI
import MMXLauncherPlusKit
import SwiftUI

/// A newer version for one profile: the tested recipe, or an upstream release newer than it.
struct UpdateOffer: Equatable {
    var version: String
    /// The release to build instead of the pinned recipe. Nil for the tested recipe.
    var engine: EngineUpdate?
    var notes: [VersionChanges]
    var installedRelease: String?
}

extension AppModel {
    /// Asks GitHub for each game's newest release, at most once a day unless `force`.
    func checkForRecipeUpdates(force: Bool = false) async {
        guard !checkingRecipes else { return }
        if Store.isOverridden { return }

        let games = force
            ? Game.allCases
            : Game.allCases.filter { RecipeUpdateCheck.isDue(for: $0, in: recipeUpdateCache) }
        guard !games.isEmpty else { return }

        checkingRecipes = true
        defer { checkingRecipes = false }
        recipeCheckMessage = nil
        recipeCheckError = nil

        for game in games {
            do {
                guard let snapshot = try await RecipeUpdateCheck.check(game: game) else { continue }
                recipeUpdateCache.set(snapshot)
                let found = snapshot.engine?.update.map { "\($0.tag) is newer" } ?? "nothing newer"
                log.post(.info, "Checked \(game.repo) against recipe \(snapshot.recipeVersion): \(found)", source: "Updates")
            } catch {
                let message = (error as? DownloadError)?.localizedDescription ?? error.localizedDescription
                recipeCheckError = message
                log.post(.warning, "Couldn't check \(game.repo) for updates: \(message)", source: "Updates")
            }
        }
        try? RecipeUpdateCheck.write(recipeUpdateCache, to: DataFolder.recipeUpdateCache)

        if force, recipeCheckError == nil {
            let outdated = profiles.filter { hasUpdate(for: $0) }.count
            recipeCheckMessage = outdated == 0
                ? String(localized: "All profiles have the latest version.")
                : String(localized: "Profiles with an update: \(outdated)")
        }
    }

    /// Returns a newer tested `BuildRecipe` for `profile`, or `nil` when it already matches or exceeds the current recipe.
    func availableRecipeUpdate(for profile: Profile) -> BuildRecipe? {
        RecipeUpdateCheck.availableRecipe(
            for: profile.game,
            installedVersion: profile.gameVersion,
            cache: recipeUpdateCache
        )
    }

    func hasUpdate(for profile: Profile) -> Bool {
        availableRecipeUpdate(for: profile) != nil || updateOffer(for: profile) != nil
    }

    /// The version to offer `profile`. Nil when it's up to date, or when only the recipe's number changed
    /// and the upstream release is the same (`RecipeUpdateBanner` says that).
    func updateOffer(for profile: Profile) -> UpdateOffer? {
        let installed = BuildRecipe.release(ofVersion: profile.gameVersion, game: profile.game)
        let state = recipeUpdateCache.snapshot(for: profile.game)?.engine
        if let recipe = availableRecipeUpdate(for: profile) {
            guard recipe.release != installed else { return nil }
            return UpdateOffer(
                version: recipe.release,
                notes: state?.notes(for: recipe.release, since: installed) ?? [],
                installedRelease: installed
            )
        }
        guard let engine = RecipeUpdateCheck.availableEngineUpdate(
            for: profile.game, installedVersion: profile.gameVersion, cache: recipeUpdateCache
        ) else { return nil }
        return UpdateOffer(
            version: engine.tag,
            engine: engine,
            notes: state?.notes(for: engine.tag, since: installed) ?? [],
            installedRelease: installed
        )
    }

    /// Why `profile` can't be updated right now, or nil when it can.
    func updateDisabledReason(for profile: Profile) -> String? {
        if rom(for: profile.game) == nil { return String(localized: "Choose a verified ROM first") }
        if isPlaying { return String(localized: "Quit the game to update") }
        if install != nil { return String(localized: "Wait for the build to finish") }
        return nil
    }

    /// Updates `profile` in place to what its banner offers, or rebuilds the version it has.
    func rebuildOutdatedProfile(_ profile: Profile) {
        let engine = updateOffer(for: profile)?.engine
        selection = profile.uuid
        forceWelcome = false
        sidebar = SidebarItem(profile.game)
        startInstall(for: profile.game, rebuilding: profile, update: engine)
    }
}

extension Profile {
    /// "v2.4.19 (2026.12.19.1)" for a tested recipe, "v2.4.20" for an upstream release.
    var versionLabel: String {
        guard let release = BuildRecipe.release(ofVersion: gameVersion, game: game), release != gameVersion else { return gameVersion }
        return "\(release) (\(gameVersion))"
    }
}

/// The update a profile can get, on its Play page.
struct ProfileUpdateBanner: View {
    @Environment(AppModel.self) private var model
    let profile: Profile

    var body: some View {
        if let offer = model.updateOffer(for: profile) {
            EngineUpdateBanner(
                engine: BuildRecipe.current(for: profile.game)?.upstream.repo ?? profile.game.displayName,
                version: offer.version,
                isTested: offer.engine == nil,
                installedVersion: offer.installedRelease,
                versions: offer.notes,
                repo: BuildRecipe.current(for: profile.game)?.upstream,
                disabledReason: model.updateDisabledReason(for: profile),
                accentText: Palette.accentText
            ) {
                model.rebuildOutdatedProfile(profile)
            }
        } else if let recipe = model.availableRecipeUpdate(for: profile) {
            RecipeUpdateBanner(recipe: recipe, profile: profile)
        }
    }
}

/// Banner shown on a Play page when the same upstream release has a newer tested build recipe.
struct RecipeUpdateBanner: View {
    @Environment(AppModel.self) private var model
    let recipe: BuildRecipe
    let profile: Profile

    var body: some View {
        let hasROM = model.rom(for: profile.game) != nil
        let canRebuild = hasROM && !model.isPlaying && model.install == nil

        HStack(spacing: Space.lg) {
            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                .font(.title2)
                .foregroundStyle(Palette.accentText)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Newer build recipe \(recipe.version) is available")
                    .font(.headline)
                    .gridProbe("recipe-update-title", area: "recipe-update-banner", edge: "leading")

                Text("Rebuild \(profile.name) in one click. Your saves, config.ini, and mods stay.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .gridProbe("recipe-update-summary", area: "recipe-update-banner", edge: "leading")
            }

            Spacer(minLength: Space.lg)

            Button("Rebuild") {
                model.rebuildOutdatedProfile(profile)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!canRebuild)
            .help(
                hasROM
                    ? String(localized: "Rebuild \(profile.name) with recipe \(recipe.version). Your saves, config.ini, and mods stay. (⇧⌘U)")
                    : String(localized: "Choose a verified ROM first")
            )
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
        .frame(width: 560, alignment: .leading)
        .cardBackground(Radius.banner)
        .gridArea("recipe-update-banner", inset: Space.md)
        .accessibilityElement(children: .contain)
    }
}