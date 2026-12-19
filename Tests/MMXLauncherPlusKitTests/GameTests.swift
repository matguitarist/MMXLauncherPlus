import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("MMXLauncherPlusKit")
struct GameTests {
    @Test("Game.allCases covers the SNES Mega Man X trilogy in order")
    func gameAllCasesAndMetadata() {
        #expect(Game.allCases == [.x1, .x2, .x3, .x4, .x5, .x6])

        #expect(Game.x1.displayName == "Mega Man X")
        #expect(Game.x1.shortName == "X1")
        #expect(Game.x1.repo == "mstan/MegaManXSNESRecomp")
        #expect(Game.x1.executableName == "MegaManXSNESRecomp")
        #expect(Game.x1.romFilename == "mmx.sfc")
        #expect(Game.x1.mapping == .lorom)
        #expect(Game.x1.expectedSize == nil)
        #expect(Game.x1.isPlayableInCurrentMilestone == true)

        #expect(Game.x2.displayName == "Mega Man X2")
        #expect(Game.x2.shortName == "X2")
        #expect(Game.x2.repo == "mstan/MegaManX2Recomp")
        #expect(Game.x2.executableName == "MegaManX2SNESRecomp")
        #expect(Game.x2.romFilename == "mmx2.sfc")
        #expect(Game.x2.mapping == .loromCx4)
        #expect(Game.x2.expectedSize == 1_572_864)
        #expect(Game.x2.isPlayableInCurrentMilestone == true)

        #expect(Game.x3.displayName == "Mega Man X3")
        #expect(Game.x3.shortName == "X3")
        #expect(Game.x3.repo == "mstan/MegamanX3SNESRecomp")
        #expect(Game.x3.executableName == "MegaManX3SNESRecomp")
        #expect(Game.x3.romFilename == "mmx3.sfc")
        #expect(Game.x3.mapping == .loromCx4)
        #expect(Game.x3.expectedSize == 2_097_152)
        #expect(Game.x3.isPlayableInCurrentMilestone == true)
    }

    @Test("Expected SHA-256 hashes and CRC32 checksums match rom_identity.txt")
    func hashesAndCRC32() {
        #expect(Game.x1.expectedSHA256 == "b8f70a6e7fb93819f79693578887e2c11e196bdf1ac6ddc7cb924b1ad0be2d32")
        #expect(Game.x2.expectedSHA256 == "f3246755f608a1e1dc9c848b61da3b824c7853b29b3be40df6fc7f2793a887ed")
        #expect(Game.x3.expectedSHA256 == "65b03268afac296330e8ff8d60dd0825879e13ed658b37713c034a3bd074f1d7")
        #expect(Game.allCases.allSatisfy { $0.expectedSHA256.count == 64 })

        #expect(Game.x1.expectedCRC32 == 0xDED53C64)
        #expect(Game.x1.expectedCRC32Hex == "DED53C64")
        #expect(Game.x2.expectedCRC32 == 0x947B0355)
        #expect(Game.x2.expectedCRC32Hex == "947B0355")
        #expect(Game.x3.expectedCRC32 == 0xFA0FE671)
        #expect(Game.x3.expectedCRC32Hex == "FA0FE671")
    }

    @Test("Donor shared resource keys match X1 preloaded mod expectations")
    func sharedResourceKeys() {
        #expect(Game.x1.sharedResourceKey == nil)
        #expect(Game.x2.sharedResourceKey == "megaman-x.source.x2")
        #expect(Game.x3.sharedResourceKey == "megaman-x.source.x3")
    }

    @Test("SaveLayout.mmx configures saves, password SRM, config, and backup detection")
    func saveLayoutMMX() {
        let layout = SaveLayout.mmx
        #expect(layout.folder == "saves")
        #expect(layout.settings.contains("config.ini"))
        #expect(layout.settings.contains("mmx-password.srm"))
        #expect(layout.settings.contains("mmx-password.srm.bak"))
        #expect(layout.settings.contains("mods/preloaded/state.toml"))
        #expect(layout.isBackup(["mmx-password.srm"]))
        #expect(layout.isBackup(["slot0.state"]))
        #expect(!layout.isBackup(["notes.txt"]))
        #expect(layout.notCopied.contains("previous"))
        #expect(layout.notCopied.contains("rebuild.partial"))
    }

    @Test("Credits include all required contributors and PolyForm Noncommercial notice")
    func creditsMetadata() {
        #expect(Credits.recompAuthor == "mstan")
        #expect(Credits.engineGroup == "RetroPortingToolKit")
        #expect(Credits.saberZeroAuthor == "RaphaelAzev")
        #expect(Credits.projectZeroName == "Project Zero")
        #expect(Credits.upstreamLicenseName == "PolyForm Noncommercial 1.0.0")
        #expect(Credits.noncommercialNotice.contains("PolyForm Noncommercial 1.0.0"))
        #expect(Credits.megaManXRecomp.absoluteString == "https://github.com/mstan/MegaManXSNESRecomp")
        #expect(Credits.snesrecomp.absoluteString == "https://github.com/RetroPortingToolKit/snesrecomp")
    }
}
