import Foundation

/// A SNES *Mega Man X* trilogy entry supported by MMX Launcher Plus.
public enum Game: String, CaseIterable, Codable, Identifiable, Sendable {
    case x1
    case x2
    case x3

    /// SNES cartridge memory mapping used by the ROM and `snesrecomp`.
    public enum ROMMapping: String, Codable, Sendable {
        case lorom = "LoROM"
        case loromCx4 = "LoROM + Cx4"
    }

    public var id: String { rawValue }

    /// Full title shown in the sidebar and window header.
    public var displayName: String {
        switch self {
        case .x1: "Mega Man X"
        case .x2: "Mega Man X2"
        case .x3: "Mega Man X3"
        }
    }

    /// Short label for badges and compact columns.
    public var shortName: String {
        switch self {
        case .x1: "X1"
        case .x2: "X2"
        case .x3: "X3"
        }
    }

    /// Upstream GitHub repository (`owner/name`).
    public var repo: String {
        switch self {
        case .x1: "mstan/MegaManXSNESRecomp"
        case .x2: "mstan/MegaManX2Recomp"
        case .x3: "mstan/MegamanX3SNESRecomp"
        }
    }

    /// Upstream GitHub repository URL.
    public var repoURL: URL {
        URL(string: "https://github.com/\(repo)")!
    }

    /// Name of the compiled native macOS executable inside the profile's `game/` folder.
    public var executableName: String {
        switch self {
        case .x1: "MegaManXSNESRecomp"
        case .x2: "MegaManX2SNESRecomp"
        case .x3: "MegaManX3SNESRecomp"
        }
    }

    /// Canonical ROM filename expected by upstream build scripts.
    public var romFilename: String {
        switch self {
        case .x1: "mmx.sfc"
        case .x2: "mmx2.sfc"
        case .x3: "mmx3.sfc"
        }
    }

    /// Supported No-Intro release name.
    public var romTitle: String {
        switch self {
        case .x1: "Mega Man X (USA) (Rev 1)"
        case .x2: "Mega Man X2 (USA)"
        case .x3: "Mega Man X3 (USA)"
        }
    }

    /// Lowercase SHA-256 digest of the unheadered ROM (after stripping any 512-byte copier header).
    public var expectedSHA256: String {
        switch self {
        case .x1: "b8f70a6e7fb93819f79693578887e2c11e196bdf1ac6ddc7cb924b1ad0be2d32"
        case .x2: "f3246755f608a1e1dc9c848b61da3b824c7853b29b3be40df6fc7f2793a887ed"
        case .x3: "65b03268afac296330e8ff8d60dd0825879e13ed658b37713c034a3bd074f1d7"
        }
    }

    /// Expected CRC32 of the unheadered ROM.
    public var expectedCRC32: UInt32 {
        switch self {
        case .x1: 0xDED53C64
        case .x2: 0x947B0355
        case .x3: 0xFA0FE671
        }
    }

    /// Uppercase hexadecimal CRC32 string matching `rom_identity.txt`.
    public var expectedCRC32Hex: String {
        String(format: "%08X", expectedCRC32)
    }

    /// Exact unheadered ROM size in bytes when known from upstream `rom_identity.txt`.
    public var expectedSize: Int? {
        switch self {
        case .x1: nil
        case .x2: 1_572_864
        case .x3: 2_097_152
        }
    }

    /// SNES cartridge memory mapping.
    public var mapping: ROMMapping {
        switch self {
        case .x1: .lorom
        case .x2, .x3: .loromCx4
        }
    }

    /// True when the game can be built and played in this version of the launcher.
    public var isPlayableInCurrentMilestone: Bool {
        true
    }

    /// Shared donor ROM resource key used by X1 preloaded mods (`nil` for X1 itself).
    public var sharedResourceKey: String? {
        switch self {
        case .x1: nil
        case .x2: "megaman-x.source.x2"
        case .x3: "megaman-x.source.x3"
        }
    }

    /// Common No-Intro / RetroArch names used when searching the player's SNES media folders.
    public var releaseNames: [String] {
        switch self {
        case .x1: ["Mega Man X (USA) (Rev 1)", "Mega Man X (USA)", "Mega Man X"]
        case .x2: ["Mega Man X2 (USA)", "Mega Man X2"]
        case .x3: ["Mega Man X3 (USA)", "Mega Man X3"]
        }
    }

    /// Unheadered MD5 hash used by RetroAchievements for each supported USA SNES ROM.
    public var retroAchievementsHash: String {
        switch self {
        case .x1: "df1cc0c8c8c4b61e3b834cc03366611c"
        case .x2: "67905b989b00046db06df3434ed79f04"
        case .x3: "cfe8c11f0dce19e4fa5f3fd75775e47c"
        }
    }
}
