import Foundation
import MMXLauncherPlusKit
import SwiftUI

extension AppModel {
    /// Checks tested build recipes and upstream commits for each game, cached once a day.
    func checkForRecipeUpdates(force: Bool = false) async {
        guard !checkingRecipes else { return }
        if !force, Store.isOverridden { return }

        let games = force
            ? Game.allCases
            : Game.allCases.filter { RecipeUpdateCheck.isDue(for: $0, in: recipeUpdateCache) }
        guard !games.isEmpty else { return }

        checkingRecipes = true
        defer { checkingRecipes = false }
        recipeCheckMessage = nil

        var updated = recipeUpdateCache
        for game in games {
            if let snapshot = await RecipeUpdateCheck.check(game: game) {
                updated.set(snapshot)
                if let short = snapshot.shortUpstreamCommit {
                    log.post(.info, "Checked \(game.shortName) recipe \(snapshot.recipeVersion) (upstream \(short))", source: "Updates")
                } else {
                    log.post(.info, "Checked \(game.shortName) recipe \(snapshot.recipeVersion)", source: "Updates")
                }
            }
        }
        recipeUpdateCache = updated
        try? RecipeUpdateCheck.write(updated, to: DataFolder.recipeUpdateCache)

        if force {
            let outdated = profiles.filter { availableRecipeUpdate(for: $0) != nil }.count
            if outdated == 0 {
                recipeCheckMessage = String(localized: "All profiles use the latest tested build recipes.")
            } else {
                recipeCheckMessage = String(localized: "\(outdated) profile(s) can be rebuilt with a newer recipe.")
            }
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

    /// Rebuilds an existing profile in place from the latest tested recipe while keeping saves, `config.ini`, and mods.
    func rebuildOutdatedProfile(_ profile: Profile) {
        selection = profile.uuid
        forceWelcome = false
        sidebar = SidebarItem(profile.game)
        startInstall(for: profile.game, rebuilding: profile)
    }
}

/// Banner shown on a Play page when a newer tested build recipe is available for the selected profile.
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
