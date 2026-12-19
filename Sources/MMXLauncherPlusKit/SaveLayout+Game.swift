@_exported import LauncherKit

// Profile names, copying a profile, keeping its saves, and save backups come from LauncherKit.

public extension SaveLayout {
    /// The PlayStation ports keep their memory cards (`card1.mcd`) in `saves/` too. Save states live in `saves/`, while `config.ini`, password saves (`mmx-password.srm` and `.bak`),
    /// and preloaded mod state (`mods/preloaded/state.toml`) live alongside the executable and are kept
    /// beside saves when a profile is deleted. Copies skip previous builds and in-progress rebuilds.
    static let mmx = SaveLayout(
        folder: "saves",
        settings: [
            "config.ini",
            "mmx-password.srm",
            "mmx-password.srm.bak",
            "mods/preloaded/state.toml",
            // The PlayStation ports' settings, keys, controllers and mod choices.
            "settings.toml",
            "keybinds.ini",
            "input.ini",
            "mods/state.toml",
        ],
        isBackup: { names in
            names.contains {
                $0.hasSuffix(".mcd") || $0.hasSuffix(".srm") || $0.hasSuffix(".srm.bak") || $0.hasSuffix(".sav") || $0.hasSuffix(".state") || $0.hasPrefix("slot")
            }
        },
        notCopied: ["previous", "rebuild.partial", "update.partial", "rollback.partial"]
    )
}
