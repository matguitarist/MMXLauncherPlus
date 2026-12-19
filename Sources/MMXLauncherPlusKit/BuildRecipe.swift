import Foundation

/// Everything needed to build a native macOS port of a *Mega Man X* title from pinned sources.
public struct BuildRecipe: Codable, Equatable, Sendable {
    public var version: String
    /// The upstream release these sources are ("v2.4.19"), or the last one before the pinned commit.
    public var release: String
    public var game: Game
    public var repoURL: String
    public var commit: String
    /// The submodules' commits, checked after the checkout. Nil for an engine update: the release's own commit says them.
    public var engineCommit: String?
    public var recompUICommit: String?

    public init(
        version: String,
        release: String,
        game: Game,
        repoURL: String,
        commit: String,
        engineCommit: String?,
        recompUICommit: String?
    ) {
        self.version = version
        self.release = release
        self.game = game
        self.repoURL = repoURL
        self.commit = commit
        self.engineCommit = engineCommit
        self.recompUICommit = recompUICommit
    }

    /// Name of the compiled macOS executable (`MegaManXSNESRecomp`, etc.).
    public var executable: String { game.executableName }

    /// Stable folder name for this pinned recipe checkout (`x1-2026.12.12.1`, etc.).
    /// A release's tag can hold any character, so anything but letters, digits, "." and "-" becomes "_".
    public var folderName: String {
        let safe = version.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") ? $0 : "_" }
        return "\(game.rawValue)-\(String(safe))"
    }

    /// First 8 hex characters of the pinned upstream commit.
    public var shortCommit: String { String(commit.prefix(8)) }

    /// Parsed upstream repository URL.
    public var repositoryURL: URL? { URL(string: repoURL) }

    /// Browser URL for the pinned upstream commit.
    public var commitURL: URL? {
        let base = repoURL.hasSuffix(".git") ? String(repoURL.dropLast(4)) : repoURL
        return URL(string: "\(base)/commit/\(commit)")
    }

    /// Pinned Apple Silicon build recipe for *Mega Man X* (`mstan/MegaManXSNESRecomp` v2.4.19).
    public static let x1 = BuildRecipe(
        version: "2026.12.19.1",
        release: "v2.4.19",
        game: .x1,
        repoURL: "https://github.com/mstan/MegaManXSNESRecomp.git",
        commit: "fe7dc88e64e8cb5f98d3e069efd9698d0255f745",
        engineCommit: "60d8b0d816c3218528d26f62613ddcc0acc99732",
        recompUICommit: "78206efd99cda2f9e1345377c4e5421dfdc61906"
    )

    /// Pinned Apple Silicon build recipe for *Mega Man X2* (`mstan/MegaManX2Recomp` v0.2.4, LoROM + Cx4).
    public static let x2 = BuildRecipe(
        version: "2026.12.13.1",
        release: "v0.2.4",
        game: .x2,
        repoURL: "https://github.com/mstan/MegaManX2Recomp.git",
        commit: "2f284a391ed7b47144faf8c3b6ed38ab437ce520",
        engineCommit: "72cecbd6fd27aeaed5e37686eeff3e81044f8e0f",
        recompUICommit: "5faf8cddbc67d370453f8783d52b4cd438c08dd4"
    )

    /// Pinned Apple Silicon build recipe for *Mega Man X3* (`mstan/MegamanX3SNESRecomp` v0.1.1, LoROM + Cx4).
    public static let x3 = BuildRecipe(
        version: "2026.12.13.1",
        release: "v0.1.1",
        game: .x3,
        repoURL: "https://github.com/mstan/MegamanX3SNESRecomp.git",
        commit: "fbe4ea823801ab8889d5b739aa4cfc24514e3f0b",
        engineCommit: "635c5581204c82a959c193128c61ab6024c59338",
        recompUICommit: "8e64092ddb793be4e8ae3777a733c57e7053af90"
    )

    /// Pinned Apple Silicon build recipe for *Mega Man X4* (`mstan/MegaManX4Recomp`, the PlayStation game).
    public static let x4 = BuildRecipe(
        version: "2026.12.19.1",
        release: "v1.0.38-alpha.1",
        game: .x4,
        repoURL: "https://github.com/mstan/MegaManX4Recomp.git",
        commit: "ea644c01de6bcf91ec7f44364e5239783a1ed6e7",
        engineCommit: psxrecomp,
        recompUICommit: psxRecompUI
    )

    /// Pinned Apple Silicon build recipe for *Mega Man X5* (`mstan/MegaManX5Recomp`, the PlayStation game).
    public static let x5 = BuildRecipe(
        version: "2026.12.19.1",
        release: "v1.0.5-mod-compat.1",
        game: .x5,
        repoURL: "https://github.com/mstan/MegaManX5Recomp.git",
        commit: "f87c389d3e1df596ca9cd94a3e94ed99e035fe67",
        engineCommit: psxrecomp,
        recompUICommit: psxRecompUI
    )

    /// Pinned Apple Silicon build recipe for *Mega Man X6* (`mstan/MegaManX6Recomp`, the PlayStation game).
    public static let x6 = BuildRecipe(
        version: "2026.12.19.1",
        release: "v1.3.12-alpha",
        game: .x6,
        repoURL: "https://github.com/mstan/MegaManX6Recomp.git",
        commit: "f886618dfa6113544b425fb97c6a241c9c27c090",
        engineCommit: psxrecomp,
        recompUICommit: psxRecompUI
    )

    /// False until the recipe was built and played on a Mac: X6 waits for a v1.1 disc.
    public var isTested: Bool { game != .x6 }

    /// The engine and menu all three PlayStation ports pin.
    private static let psxrecomp = "3f4d99dba92bd516ac19607d9ad10219322dfbcc"
    private static let psxRecompUI = "41db92da418e48eebd8d6ff7bcbd83c87a219738"

    /// Returns the pinned build recipe for `game`.
    public static func current(for game: Game) -> BuildRecipe? {
        switch game {
        case .x1: .x1
        case .x2: .x2
        case .x3: .x3
        case .x4: .x4
        case .x5: .x5
        case .x6: .x6
        }
    }
}
