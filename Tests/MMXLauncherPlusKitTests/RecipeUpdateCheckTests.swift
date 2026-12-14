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
            checkedAt: now.addingTimeInterval(-600)
        ))
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x2,
            recipeVersion: BuildRecipe.x2.version,
            pinnedCommit: BuildRecipe.x2.commit,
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
            upstreamCommit: "abcdef1234567890",
            upstreamDate: stamp,
            checkedAt: stamp
        ))
        cache.set(RecipeUpdateCheck.GameSnapshot(
            game: .x3,
            recipeVersion: BuildRecipe.x3.version,
            pinnedCommit: BuildRecipe.x3.commit,
            upstreamCommit: BuildRecipe.x3.commit,
            checkedAt: stamp
        ))

        try RecipeUpdateCheck.write(cache, to: file)
        let loaded = RecipeUpdateCheck.read(from: file)
        #expect(loaded == cache)
        #expect(loaded?.snapshot(for: .x1)?.hasUpstreamCommits == true)
        #expect(loaded?.snapshot(for: .x1)?.shortUpstreamCommit == "abcdef12")
        #expect(loaded?.snapshot(for: .x3)?.hasUpstreamCommits == false)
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
}
