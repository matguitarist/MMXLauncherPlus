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

    /// True when `candidate` is strictly newer than `installed` using numeric dotted version comparison.
    public static func isNewer(_ candidate: String, than installed: String) -> Bool {
        ReleaseVersion.isNewer(candidate, than: installed)
    }

    /// True when this recipe's version is newer than a profile's `installedVersion`.
    public func isNewer(than installedVersion: String) -> Bool {
        Self.isNewer(version, than: installedVersion)
    }
}

/// Checks for newer tested build recipes and upstream commits per game, cached once a day.
public enum RecipeUpdateCheck {
    public static let interval: TimeInterval = UpdateSchedule.defaultInterval

    /// Cached check result for a single game in the trilogy.
    public struct GameSnapshot: Codable, Equatable, Sendable {
        public var game: Game
        public var recipeVersion: String
        public var pinnedCommit: String
        public var upstreamCommit: String?
        public var upstreamDate: Date?
        public var checkedAt: Date

        public init(
            game: Game,
            recipeVersion: String,
            pinnedCommit: String,
            upstreamCommit: String? = nil,
            upstreamDate: Date? = nil,
            checkedAt: Date = .now
        ) {
            self.game = game
            self.recipeVersion = recipeVersion
            self.pinnedCommit = pinnedCommit
            self.upstreamCommit = upstreamCommit
            self.upstreamDate = upstreamDate
            self.checkedAt = checkedAt
        }

        /// True when the tested recipe version is newer than `installedVersion`.
        public func hasRecipeUpdate(for installedVersion: String) -> Bool {
            BuildRecipe.isNewer(recipeVersion, than: installedVersion)
        }

        /// True when upstream GitHub has commits beyond the recipe's pinned commit.
        public var hasUpstreamCommits: Bool {
            guard let upstreamCommit, !upstreamCommit.isEmpty else { return false }
            return upstreamCommit != pinnedCommit
        }

        /// First 8 hex characters of `upstreamCommit`, when present.
        public var shortUpstreamCommit: String? {
            upstreamCommit.map { String($0.prefix(8)) }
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

    /// True when `game` has no cached snapshot or its snapshot is older than `interval`.
    public static func isDue(for game: Game, in cache: Cache?, now: Date = .now) -> Bool {
        isDue(lastCheck: cache?.snapshot(for: game)?.checkedAt, now: now)
    }

    /// Returns the tested `BuildRecipe` for `game` when it is newer than `installedVersion`, or `nil` if up to date.
    public static func availableRecipe(
        for game: Game,
        installedVersion: String,
        cache: Cache? = nil
    ) -> BuildRecipe? {
        guard let current = BuildRecipe.current(for: game) else { return nil }
        if current.isNewer(than: installedVersion) {
            return current
        }
        if let snapshot = cache?.snapshot(for: game), snapshot.hasRecipeUpdate(for: installedVersion) {
            return current
        }
        return nil
    }

    /// Checks a single game's tested recipe and (best-effort) upstream commit on GitHub.
    public static func check(
        game: Game,
        options: DownloadOptions = DownloadOptions(),
        now: Date = .now
    ) async -> GameSnapshot? {
        guard let recipe = BuildRecipe.current(for: game) else { return nil }
        let head = try? await recipe.upstream.latestCommit(options: options)
        let stamp = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        return GameSnapshot(
            game: game,
            recipeVersion: recipe.version,
            pinnedCommit: recipe.commit,
            upstreamCommit: head?.sha,
            upstreamDate: head?.date,
            checkedAt: stamp
        )
    }

    public static func read(from file: URL) -> Cache? {
        UpdateSchedule.readCache(Cache.self, from: file)
    }

    public static func write(_ cache: Cache, to file: URL) throws {
        try UpdateSchedule.writeCache(cache, to: file)
    }
}
