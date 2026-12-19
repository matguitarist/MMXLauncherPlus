import Foundation

/// Credits, upstream project links, and licensing notices for MMX Launcher Plus.
public enum Credits {
    public static let recompAuthor = "mstan"
    public static let engineGroup = "RetroPortingToolKit"
    public static let saberZeroAuthor = "RaphaelAzev"
    public static let projectZeroName = "Project Zero"

    public static let mstanProfile = URL(string: "https://github.com/mstan")!
    public static let retroPortingToolKit = URL(string: "https://github.com/RetroPortingToolKit")!
    public static let raphaelAzevProfile = URL(string: "https://github.com/RaphaelAzev")!

    public static let megaManXRecomp = Game.x1.repoURL
    public static let megaManX2Recomp = Game.x2.repoURL
    public static let megaManX3Recomp = Game.x3.repoURL
    public static let snesrecomp = URL(string: "https://github.com/RetroPortingToolKit/snesrecomp")!
    public static let psxrecomp = URL(string: "https://github.com/RetroPortingToolKit/psxrecomp")!
    /// Reads CHD discs; built into the launcher (Vendor/libchdr).
    public static let libchdr = URL(string: "https://github.com/rtissera/libchdr")!
    public static let recompUI = URL(string: "https://github.com/RetroPortingToolKit/recomp-ui")!

    public static let upstreamLicenseName = "PolyForm Noncommercial 1.0.0"
    public static let upstreamLicenseURL = URL(string: "https://github.com/mstan/MegaManXSNESRecomp/blob/main/LICENSE")!
    public static let upstreamPermissionsURL = URL(string: "https://github.com/mstan/MegaManXSNESRecomp/blob/main/PERMISSIONS.md")!
    public static let polyFormNoncommercialURL = URL(string: "https://polyformproject.org/licenses/noncommercial/1.0.0/")!

    public static let noncommercialNotice =
        "MegaManXSNESRecomp, MegaManX2Recomp, MegamanX3SNESRecomp, MegaManX5Recomp, MegaManX6Recomp, snesrecomp, and psxrecomp are licensed under PolyForm Noncommercial 1.0.0 (with PERMISSIONS.md); MegaManX4Recomp is MIT. MMX Launcher Plus is MIT-licensed and ships no ROMs, discs, generated C code, or copyrighted Capcom assets."
}
