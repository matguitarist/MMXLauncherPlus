import AchievementsKitUI
import FileKit
import MMXLauncherPlusKit
import SwiftUI

extension AchievementsLibrary<Game> {
    nonisolated static let storage = AchievementsAccountStore.Storage(
        keychainService: "com.mathieuares.mmxlauncherplus.retroachievements"
    )

    /// Each game's achievements by its USA SNES ROM's MD5. A test run keeps sign-in in memory
    /// and never contacts the site.
    static func mmx() -> AchievementsLibrary<Game> {
        let storage = Store.isOverridden
            ? AchievementsAccountStore.Storage(
                keychain: .inMemory(service: "MMXLauncherPlus.achievements.test"),
                defaultsSuite: "MMXLauncherPlus.achievements.test"
            )
            : Self.storage
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
        let agent = RetroAchievementsClient.userAgent(app: "MMXLauncherPlus", version: version)
        let store = AchievementsAccountStore(storage: storage, client: RetroAchievementsClient(userAgent: agent))
        return AchievementsLibrary(store: store, fetches: !Store.isOverridden) { $0.retroAchievementsHash }
    }

    static func words(_ game: Game) -> AchievementsWords {
        AchievementsWords(
            gameName: game.displayName,
            note: String(localized: "Unlocks in softcore, from any emulator. Earning them in this game comes in a later version."),
            title: String(localized: "\(game.displayName) Achievements"),
            help: String(localized: "Show \(game.displayName)’s achievements on RetroAchievements")
        )
    }

    static var appearance: AchievementsAppearance {
        var look = AchievementsAppearance()
        look.spacing.xs = Space.xs
        look.spacing.sm = Space.sm
        look.spacing.md = Space.md
        look.spacing.lg = Space.lg
        look.badgeCornerRadius = Radius.control
        look.loadsBadges = !Store.isOverridden
        return look
    }
}

enum SeedAchievements {
    static var all: [Game: AchievementProgress] {
        Dictionary(uniqueKeysWithValues: Game.allCases.map { ($0, progress(for: $0)) })
    }

    static func progress(for game: Game) -> AchievementProgress {
        .sample(title: game.displayName, achievements: [
            ("Highway Rescue", "Complete the intro stage", 5),
            ("Maverick Hunter", "Defeat your first Maverick boss", 10),
            ("Armor Upgrade", "Find a Dr. Light capsule", 10),
            ("Full Charge", "Collect every Heart Tank", 25),
            ("Sigma’s Fall", "Finish the campaign", 50),
        ], unlocked: [1, 2])
    }
}

struct AchievementsSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        AchievementsSignInSection(store: model.achievements.store) {
            Text("Shows the achievements of Mega Man X, X2, and X3 and what you’ve unlocked on their pages. Your password is only sent to retroachievements.org to sign in; the token it returns is kept in the Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
