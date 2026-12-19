import DownloadKit
import Foundation
@_exported import LauncherKit

extension BuildRecipe {
    /// Upstream GitHub repository (`owner/repo`) parsed from `repoURL`.
    public var upstream: UpstreamRepo {
        let trimmed = repoURL.hasSuffix(".git") ? String(repoURL.dropLast(4)) : repoURL
        let parts = trimmed.split(separator: "/").map(String.init)
        if parts.count >= 2 {
            return UpstreamRepo(owner: parts[parts.count - 2], repo: parts[parts.count - 1])
        }
        return UpstreamRepo(owner: "mstan", repo: "MegaManXSNESRecomp")
    }

    /// This recipe with the sources of an upstream release newer than the pinned one. Its version is the release's tag.
    public func building(_ update: EngineUpdate) -> BuildRecipe {
        var copy = self
        copy.version = update.tag
        copy.release = update.tag
        copy.commit = update.commit
        copy.snesrecompCommit = nil
        copy.recompUICommit = nil
        return copy
    }

    /// True for the launcher's own recipe numbers ("2026.12.19.1"), false for an upstream release's tag ("v2.4.19").
    public static func isRecipeVersion(_ version: String) -> Bool {
        version.wholeMatch(of: /\d{4}\.\d{1,2}\.\d{1,2}\.\d+/) != nil
    }

    /// The upstream release a profile was built from, or nil for a recipe number this launcher doesn't know.
    public static func release(ofVersion version: String, game: Game) -> String? {
        guard isRecipeVersion(version) else { return version }
        if let recipe = current(for: game), recipe.version == version { return recipe.release }
        return game == .x1 && version == "2026.12.12.1" ? "v2.4.17" : nil
    }

    /// What Rebuild builds for a profile: its own release when that is newer than the pinned one, else the pinned recipe.
    /// Without this, rebuilding a profile updated to a newer release would take it back to the older one.
    public static func rebuilding(game: Game, installedVersion: String, installedCommit: String?) -> BuildRecipe? {
        guard let recipe = current(for: game) else { return nil }
        guard !isRecipeVersion(installedVersion), let installedCommit, !installedCommit.isEmpty,
              RecipeUpdateCheck.availableRecipe(for: game, installedVersion: installedVersion) == nil
        else { return recipe }
        return recipe.building(EngineUpdate(tag: installedVersion, commit: installedCommit))
    }

    /// True when `candidate` is strictly newer than `installed` using numeric dotted version comparison.
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        ReleaseVersion.isNewer(candidate, than: installed)
    }

    /// True when this recipe's version is newer than a profile's `installedVersion`.
    public func isNewer(than installedVersion: String) -> Bool {
        Self.isNewer(version, than: installedVersion)
    }
}

/// Checks for newer tested build recipes and upstream releases per game, cached once a day.
public enum RecipeUpdateCheck {
    public static let interval: TimeInterval = UpdateSchedule.defaultInterval

    /// Cached check result for a single game in the trilogy.
    public struct GameSnapshot: Codable, Equatable, Sendable {
        public var game: Game
        public var recipeVersion: String
        public var pinnedCommit: String
        /// The newest upstream release next to the pinned commit; nil when GitHub couldn't be asked.
        public var engine: EngineUpdateState?
        public var checkedAt: Date

        public init(
            game: Game,
            recipeVersion: String,
            pinnedCommit: String,
            engine: EngineUpdateState? = nil,
            checkedAt: Date = .now
        ) {
            self.game = game
            self.recipeVersion = recipeVersion
            self.pinnedCommit = pinnedCommit
            self.engine = engine
            self.checkedAt = checkedAt
        }

        /// True when the tested recipe version is newer than `installedVersion`.
        public func hasRecipeUpdate(for installedVersion: String) -> Bool {
            BuildRecipe.isNewer(recipeVersion, than: installedVersion)
        }
    }

    /// Daily cache holding the latest snapshot per game (`x1`, `x2`, `x3`).
    public struct Cache: Codable, Equatable, Sendable {
        public var games: [String: GameSnapshot]

        public init(games: [String: GameSnapshot] = [:]) {
            self.games = games
        }

        public func snapshot(for game: Game) -> GameSnapshot? {
            games[game.rawValue]
        }

        public mutating func set(_ snapshot: GameSnapshot) {
            games[snapshot.game.rawValue] = snapshot
        }

        public var lastCheckedAt: Date? {
            games.values.map(\.checkedAt).max()
        }
    }

    /// True when no check has run yet or at least `interval` (24 hours) has elapsed since `lastCheck`.
    public static func isDue(lastCheck: Date?, now: Date = .now) -> Bool {
        UpdateSchedule.isDue(lastCheck: lastCheck, interval: interval, now: now)
    }

    /// True when `game` has no upstream answer, an answer for another pinned commit, or one older than `interval`.
    public static func isDue(for game: Game, in cache: Cache?, now: Date = .now) -> Bool {
        guard let engine = cache?.snapshot(for: game)?.engine, let recipe = BuildRecipe.current(for: game) else { return true }
        return engine.isDue(pinnedCommit: recipe.commit, interval: interval, now: now)
    }

    /// Returns the tested `BuildRecipe` for `game` when it is newer than `installedVersion`, or `nil` if up to date.
    public static func availableRecipe(
        for game: Game,
        installedVersion: String,
        cache: Cache? = nil
    ) -> BuildRecipe? {
        guard let current = BuildRecipe.current(for: game) else { return nil }
        // A profile updated to an upstream release: its tag and the recipe's number don't compare, the releases do.
        guard BuildRecipe.isRecipeVersion(installedVersion) else {
            let isVersion = installedVersion.wholeMatch(of: /[vV]?\d+(\.\d+)+/) != nil
            return isVersion && BuildRecipe.isNewer(current.release, than: installedVersion) ? current : nil
        }
        if current.isNewer(than: installedVersion) {
            return current
        }
        if let snapshot = cache?.snapshot(for: game), snapshot.hasRecipeUpdate(for: installedVersion) {
            return current
        }
        return nil
    }

    /// The upstream release to offer a profile, or nil. The tested recipe comes first: `availableRecipe` is offered before.
    public static func availableEngineUpdate(for game: Game, installedVersion: String, cache: Cache?) -> EngineUpdate? {
        guard let recipe = BuildRecipe.current(for: game),
              availableRecipe(for: game, installedVersion: installedVersion, cache: cache) == nil
        else { return nil }
        return cache?.snapshot(for: game)?.engine?.update(
            installedTag: BuildRecipe.release(ofVersion: installedVersion, game: game),
            pinnedCommit: recipe.commit
        )
    }

    /// Asks GitHub whether `game`'s project published a release newer than the pinned commit.
    public static func check(
        game: Game,
        options: DownloadOptions = DownloadOptions(),
        now: Date = .now
    ) async throws -> GameSnapshot? {
        guard let recipe = BuildRecipe.current(for: game) else { return nil }
        let engine = try await EngineUpdateCheck.fetch(repo: recipe.upstream, pinnedCommit: recipe.commit, options: options, now: now)
        return GameSnapshot(
            game: game,
            recipeVersion: recipe.version,
            pinnedCommit: recipe.commit,
            engine: engine,
            checkedAt: engine.checkedAt
        )
    }

    public static func read(from file: URL) -> Cache? {
        UpdateSchedule.readCache(Cache.self, from: file)
    }

    public static func write(_ cache: Cache, to file: URL) throws {
        try UpdateSchedule.writeCache(cache, to: file)
    }
}
