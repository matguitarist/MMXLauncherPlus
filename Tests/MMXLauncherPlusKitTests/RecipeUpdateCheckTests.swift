import Foundation
import MMXLauncherPlusKit
import Testing

@Suite("RecipeUpdateCheck")
struct RecipeUpdateCheckTests {
    @Test("BuildRecipe.isNewer compares dotted recipe versions numerically")
    func versionComparison() {
        #expect(BuildRecipe.isNewer("2026.12.13.1", than: "2026.12.12.1"))
        #expect(BuildRecipe.isNewer("2026.12.12.2", than: "2026.12.12.1"))
        #expect(BuildRecipe.isNewer("2026.12.12.10", than: "2026.12.12.2"))
        #expect(!BuildRecipe.isNewer("2026.12.12.1", than: "2026.12.12.1"))
        #expect(!BuildRecipe.isNewer("2026.12.11.1", than: "2026.12.12.1"))
        #expect(BuildRecipe.x1.isNewer(than: "2026.12.01.1"))
        #expect(!BuildRecipe.x1.isNewer(than: BuildRecipe.x1.version))
    }

    @Test("BuildRecipe.upstream parses owner and repo for X1, X2, and X3")
    func upstreamRepos() {
        #expect(BuildRecipe.x1.upstream == UpstreamRepo(owner: "mstan", repo: "MegaManXSNESRecomp"))
        #expect(BuildRecipe.x2.upstream == UpstreamRepo(owner: "mstan", repo: "MegaManX2Recomp"))
        #expect(BuildRecipe.x3.upstream == UpstreamRepo(owner: "mstan", repo: "MegamanX3SNESRecomp"))
    }

    @Test("Daily check schedule respects 24-hour interval per game")
    func dailySchedule() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(RecipeUpdateCheck.isDue(lastCheck: nil, now: now))
        #expect(!RecipeUpdateCheck.isDue(lastCheck: now.addingTimeInterval(-3600), now: now))
        #expect(RecipeUpdateCheck.isDue(lastCheck: now.addingTimeInterval(-RecipeUpdateCheck.interval - 1), now: now))

        var cache = RecipeUpdateCheck.Cache()
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x1,
            recipeVersion: BuildRecipe.x1.version,
            pinnedCommit: BuildRecipe.x1.commit,
            engine: EngineUpdateState(pinnedCommit: BuildRecipe.x1.commit, checkedAt: now.addingTimeInterval(-600)),
            checkedAt: now.addingTimeInterval(-600)
        ))
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x2,
            recipeVersion: BuildRecipe.x2.version,
            pinnedCommit: BuildRecipe.x2.commit,
            engine: EngineUpdateState(pinnedCommit: BuildRecipe.x2.commit, checkedAt: now.addingTimeInterval(-RecipeUpdateCheck.interval - 60)),
            checkedAt: now.addingTimeInterval(-RecipeUpdateCheck.interval - 60)
        ))

        #expect(!RecipeUpdateCheck.isDue(for: .x1, in: cache, now: now))
        #expect(RecipeUpdateCheck.isDue(for: .x2, in: cache, now: now))
        #expect(RecipeUpdateCheck.isDue(for: .x3, in: cache, now: now))
    }

    @Test("Cache writes and reads per-game snapshots cleanly")
    func cacheRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "mmx-recipe-cache-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let file = dir.appending(path: "recipe-updates.json")
        let stamp = Date(timeIntervalSince1970: 1_800_000_000)
        var cache = RecipeUpdateCheck.Cache()
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x1,
            recipeVersion: BuildRecipe.x1.version,
            pinnedCommit: BuildRecipe.x1.commit,
            engine: EngineUpdateState(
                pinnedCommit: BuildRecipe.x1.commit,
                update: EngineUpdate(tag: "v2.4.20", commit: "abcdef1234567890", published: stamp),
                checkedAt: stamp
            ),
            checkedAt: stamp
        ))
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x3,
            recipeVersion: BuildRecipe.x3.version,
            pinnedCommit: BuildRecipe.x3.commit,
            checkedAt: stamp
        ))

        try RecipeUpdateCheck.write(cache, to: file)
        let loaded = RecipeUpdateCheck.read(from: file)
        #expect(loaded == cache)
        #expect(loaded?.snapshot(for: .x1)?.engine?.update?.tag == "v2.4.20")
        #expect(loaded?.snapshot(for: .x3)?.engine == nil)
        #expect(loaded?.snapshot(for: .x2) == nil)
    }

    @Test("availableRecipe compares installed profile version per game")
    func availableRecipePerGame() {
        for game in Game.allCases {
            let current = BuildRecipe.current(for: game)!
            #expect(RecipeUpdateCheck.availableRecipe(for: game, installedVersion: "2026.01.01.1") == current)
            #expect(RecipeUpdateCheck.availableRecipe(for: game, installedVersion: current.version) == nil)
            #expect(RecipeUpdateCheck.availableRecipe(for: game, installedVersion: "2099.01.01.1") == nil)
        }
    }

    private func cache(offering tag: String, releases: [String]) -> RecipeUpdateCheck.Cache {
        var cache = RecipeUpdateCheck.Cache()
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x1, recipeVersion: BuildRecipe.x1.version, pinnedCommit: BuildRecipe.x1.commit,
            engine: EngineUpdateState(
                pinnedCommit: BuildRecipe.x1.commit,
                update: EngineUpdate(tag: tag, commit: "c0ffee"),
                releases: releases.map { VersionChanges(tag: $0) }
            )
        ))
        return cache
    }

    @Test("A release newer than the pin is offered once the profile has the tested recipe")
    func engineUpdateOffer() {
        let cache = cache(offering: "v2.4.21", releases: ["v2.4.21", "v2.4.20", "v2.4.19"])
        func offer(_ installed: String) -> String? {
            RecipeUpdateCheck.availableEngineUpdate(for: .x1, installedVersion: installed, cache: cache)?.tag
        }
        #expect(offer(BuildRecipe.x1.version) == "v2.4.21")
        #expect(offer("v2.4.20") == "v2.4.21")
        #expect(offer("v2.4.21") == nil)
        // An older recipe gets the tested one first.
        #expect(offer("2026.12.12.1") == nil)
        #expect(RecipeUpdateCheck.availableEngineUpdate(for: .x2, installedVersion: BuildRecipe.x2.version, cache: cache) == nil)
    }

    @Test("A profile on a release newer than the pin is never offered, or rebuilt with, the older recipe")
    func noDowngrade() {
        #expect(RecipeUpdateCheck.availableRecipe(for: .x1, installedVersion: "v2.4.20") == nil)
        #expect(RecipeUpdateCheck.availableRecipe(for: .x1, installedVersion: BuildRecipe.x1.release) == nil)
        #expect(RecipeUpdateCheck.availableRecipe(for: .x1, installedVersion: "v2.4.18") == .x1)
        #expect(RecipeUpdateCheck.availableRecipe(for: .x1, installedVersion: "snes-unify-20270101") == nil)

        let newer = BuildRecipe.rebuilding(game: .x1, installedVersion: "v2.4.20", installedCommit: "c0ffee")
        #expect(newer?.commit == "c0ffee")
        #expect(newer?.version == "v2.4.20")
        #expect(BuildRecipe.rebuilding(game: .x1, installedVersion: "v2.4.18", installedCommit: "c0ffee") == .x1)
        #expect(BuildRecipe.rebuilding(game: .x1, installedVersion: "v2.4.20", installedCommit: nil) == .x1)
        #expect(BuildRecipe.rebuilding(game: .x1, installedVersion: "2026.12.12.1", installedCommit: "old") == .x1)
    }

    @Test("An engine update builds the release's commit with the submodules it records")
    func buildingAnUpdate() {
        let recipe = BuildRecipe.x1.building(EngineUpdate(tag: "v2.5/../beta 1", commit: "c0ffee"))
        #expect(recipe.commit == "c0ffee")
        #expect(recipe.repoURL == BuildRecipe.x1.repoURL)
        #expect(recipe.snesrecompCommit == nil && recipe.recompUICommit == nil)
        #expect(recipe.folderName == "x1-v2.5_.._beta_1")
    }

    @Test("Recipe numbers map to the release they were built from")
    func releases() {
        #expect(BuildRecipe.release(ofVersion: BuildRecipe.x1.version, game: .x1) == "v2.4.19")
        #expect(BuildRecipe.release(ofVersion: "2026.12.12.1", game: .x1) == "v2.4.17")
        #expect(BuildRecipe.release(ofVersion: "v2.4.20", game: .x1) == "v2.4.20")
        #expect(BuildRecipe.release(ofVersion: "2026.01.01.1", game: .x1) == nil)
    }
}
