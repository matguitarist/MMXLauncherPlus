import Foundation

/// A *Mega Man X* game supported by MMX Launcher Plus: X1 to X3 from their SNES ROM (`snesrecomp`), X4 to X6 from their
/// PlayStation disc (`psxrecomp`).
public enum Game: String, CaseIterable, Codable, Identifiable, Sendable {
    case x1
    case x2
    case x3
    case x4
    case x5
    case x6

    /// True for the PlayStation games, which play from a disc image instead of a ROM.
    public var isDisc: Bool {
        switch self {
        case .x1, .x2, .x3: false
        case .x4, .x5, .x6: true
        }
    }

    /// The program on the disc that the port's code is generated from. Nil for the SNES games.
    public var bootFile: String? {
        switch self {
        case .x1, .x2, .x3: nil
        case .x4: "SLUS_005.61"
        case .x5: "SLUS_013.34"
        case .x6: "SLUS_013.95"
        }
    }

    /// The folder of the recompiler in the port's sources.
    public var engineFolder: String { isDisc ? "psxrecomp" : "snesrecomp" }

    /// SNES cartridge memory mapping used by the ROM and `snesrecomp`.
    public enum ROMMapping: String, Codable, Sendable {
        case lorom = "LoROM"
        case loromCx4 = "LoROM + Cx4"
        case disc = "PlayStation"
    }

    public var id: String { rawValue }

    /// Full title shown in the sidebar and window header.
    public var displayName: String {
        switch self {
        case .x1: "Mega Man X"
        case .x2: "Mega Man X2"
        case .x3: "Mega Man X3"
        case .x4: "Mega Man X4"
        case .x5: "Mega Man X5"
        case .x6: "Mega Man X6"
        }
    }

    /// Short label for badges and compact columns.
    public var shortName: String {
        switch self {
        case .x1: "X1"
        case .x2: "X2"
        case .x3: "X3"
        case .x4: "X4"
        case .x5: "X5"
        case .x6: "X6"
        }
    }

    /// Upstream GitHub repository (`owner/name`).
    public var repo: String {
        switch self {
        case .x1: "mstan/MegaManXSNESRecomp"
        case .x2: "mstan/MegaManX2Recomp"
        case .x3: "mstan/MegamanX3SNESRecomp"
        case .x4: "mstan/MegaManX4Recomp"
        case .x5: "mstan/MegaManX5Recomp"
        case .x6: "mstan/MegaManX6Recomp"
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
        case .x4: "MegaManX4Recomp"
        case .x5: "MegaManX5Recomp"
        case .x6: "mmx6-runtime"
        }
    }

    /// Canonical ROM filename expected by upstream build scripts.
    public var romFilename: String {
        switch self {
        case .x1: "mmx.sfc"
        case .x2: "mmx2.sfc"
        case .x3: "mmx3.sfc"
        case .x4: "mmx4.cue"
        case .x5: "mmx5.cue"
        case .x6: "mmx6.cue"
        }
    }

    /// Supported No-Intro release name.
    public var romTitle: String {
        switch self {
        case .x1: "Mega Man X (USA) (Rev 1)"
        case .x2: "Mega Man X2 (USA)"
        case .x3: "Mega Man X3 (USA)"
        case .x4: "Mega Man X4 (USA)"
        case .x5: "Mega Man X5 (USA)"
        case .x6: "Mega Man X6 (USA) (v1.1)"
        }
    }

    /// Lowercase SHA-256 digest of the unheadered ROM (after stripping any 512-byte copier header), or of the disc's raw
    /// 2352-byte sectors (a Redump .bin).
    public var expectedSHA256: String {
        switch self {
        case .x1: "b8f70a6e7fb93819f79693578887e2c11e196bdf1ac6ddc7cb924b1ad0be2d32"
        case .x2: "f3246755f608a1e1dc9c848b61da3b824c7853b29b3be40df6fc7f2793a887ed"
        case .x3: "65b03268afac296330e8ff8d60dd0825879e13ed658b37713c034a3bd074f1d7"
        case .x4: "3ceab06ac99add4035f912188bcbf5b16c02056f46a33d38ff0c8dbce6cb613b"
        case .x5: "be731bc4b9d3211b9267a34b8a68c769199a15479b14004ff25b67cdfebe8af4"
        case .x6: "91ef53c12c3a3eb3362d51d524d3f83cd4ff8e68bf2d2ad6c5c8ea4e0310d318"
        }
    }

    /// Expected CRC32 of the unheadered ROM.
    public var expectedCRC32: UInt32 {
        switch self {
        case .x1: 0xDED53C64
        case .x2: 0x947B0355
        case .x3: 0xFA0FE671
        case .x4: 0x84774766
        case .x5: 0x0D0CE609
        case .x6: 0x8E6D014D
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
        case .x4: 592_217_136
        case .x5: 582_954_960
        case .x6: 599_985_792
        }
    }

    /// SNES cartridge memory mapping.
    public var mapping: ROMMapping {
        switch self {
        case .x1: .lorom
        case .x2, .x3: .loromCx4
        case .x4, .x5, .x6: .disc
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
        case .x4, .x5, .x6: nil
        }
    }

    /// Common No-Intro / RetroArch names used when searching the player's SNES media folders.
    public var releaseNames: [String] {
        switch self {
        case .x1: ["Mega Man X (USA) (Rev 1)", "Mega Man X (USA)", "Mega Man X"]
        case .x2: ["Mega Man X2 (USA)", "Mega Man X2"]
        case .x3: ["Mega Man X3 (USA)", "Mega Man X3"]
        case .x4: ["Mega Man X4 (USA)", "Mega Man X4"]
        case .x5: ["Mega Man X5 (USA)", "Mega Man X5"]
        case .x6: ["Mega Man X6 (USA) (v1.1)", "Mega Man X6 (USA) (Rev 1)", "Mega Man X6 (USA)", "Mega Man X6"]
        }
    }

    /// Unheadered MD5 hash used by RetroAchievements for each supported USA SNES ROM. Empty for the PlayStation games,
    /// whose achievements the launcher doesn't show yet.
    public var retroAchievementsHash: String {
        switch self {
        case .x1: "df1cc0c8c8c4b61e3b834cc03366611c"
        case .x2: "67905b989b00046db06df3434ed79f04"
        case .x3: "cfe8c11f0dce19e4fa5f3fd75775e47c"
        case .x4, .x5, .x6: ""
        }
    }
}
