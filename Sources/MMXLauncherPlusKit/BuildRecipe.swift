import Foundation

/// Everything needed to build a native macOS port of a SNES *Mega Man X* title from pinned sources.
public struct BuildRecipe: Codable, Equatable, Sendable {
    public var version: String
    public var game: Game
    public var repoURL: String
    public var commit: String
    public var snesrecompCommit: String
    public var recompUICommit: String

    public init(
        version: String,
        game: Game,
        repoURL: String,
        commit: String,
        snesrecompCommit: String,
        recompUICommit: String
    ) {
        self.version = version
        self.game = game
        self.repoURL = repoURL
        self.commit = commit
        self.snesrecompCommit = snesrecompCommit
        self.recompUICommit = recompUICommit
    }

    /// Name of the compiled macOS executable (`MegaManXSNESRecomp`, etc.).
    public var executable: String { game.executableName }

    /// Stable folder name for this pinned recipe checkout (`x1-2026.12.12.1`, etc.).
    public var folderName: String { "\(game.rawValue)-\(version)" }

    /// First 8 hex characters of the pinned upstream commit.
    public var shortCommit: String { String(commit.prefix(8)) }

    /// Parsed upstream repository URL.
    public var repositoryURL: URL? { URL(string: repoURL) }

    /// Browser URL for the pinned upstream commit.
    public var commitURL: URL? {
        let base = repoURL.hasSuffix(".git") ? String(repoURL.dropLast(4)) : repoURL
        return URL(string: "\(base)/commit/\(commit)")
    }

    /// Pinned Apple Silicon build recipe for *Mega Man X* (`mstan/MegaManXSNESRecomp` v2.4.17).
    public static let x1 = BuildRecipe(
        version: "2026.12.12.1",
        game: .x1,
        repoURL: "https://github.com/mstan/MegaManXSNESRecomp.git",
        commit: "d12988c97fea44dfca6293792679be0a9d87afbc",
        snesrecompCommit: "af3c34538dcd59c0c690fac1a7f97945c1d7915a",
        recompUICommit: "5faf8cddbc67d370453f8783d52b4cd438c08dd4"
    )

    /// Returns the pinned build recipe for `game`, or `nil` when `game` is not yet buildable in M1.
    public static func current(for game: Game) -> BuildRecipe? {
        switch game {
        case .x1: .x1
        case .x2, .x3: nil
        }
    }
}
