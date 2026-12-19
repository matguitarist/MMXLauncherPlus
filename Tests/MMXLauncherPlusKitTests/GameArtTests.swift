import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("GameArt & RetroAchievements")
struct GameArtTests {
    @Test("Discovers SNES fanart, logo, boxart, and manual in standard media folder structure")
    func discoversSNESMedia() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appending(path: "mmx-art-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let fm = FileManager.default
        for sub in ["fanart", "logos", "2dboxes", "manuals"] {
            try fm.createDirectory(at: root.appending(path: sub, directoryHint: .isDirectory), withIntermediateDirectories: true)
        }
        try Data([0x89, 0x50]).write(to: root.appending(path: "fanart/Mega Man X (USA) (Rev 1).png"))
        try Data([0x89, 0x50]).write(to: root.appending(path: "logos/Mega Man X (USA) (Rev 1).png"))
        try Data([0x89, 0x50]).write(to: root.appending(path: "2dboxes/Mega Man X2 (USA).jpg"))
        try Data("%PDF".utf8).write(to: root.appending(path: "manuals/Mega Man X3 (USA).pdf"))

        let x1 = GameArt.find(for: .x1, romFile: "Mega Man X (USA) (Rev 1).zip", in: [root])
        #expect(x1.backdrop?.lastPathComponent == "Mega Man X (USA) (Rev 1).png")
        #expect(x1.logo?.lastPathComponent == "Mega Man X (USA) (Rev 1).png")
        #expect(x1.box == nil)

        let x2 = GameArt.find(for: .x2, romFile: nil, in: [root])
        #expect(x2.box?.lastPathComponent == "Mega Man X2 (USA).jpg")

        let x3 = GameArt.find(for: .x3, romFile: nil, in: [root])
        #expect(x3.manual?.lastPathComponent == "Mega Man X3 (USA).pdf")
    }

    @Test("RetroAchievements MD5 hashes are valid 32-hex digests for X1, X2, and X3")
    func retroAchievementsHashes() {
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        for game in Game.allCases where !game.isDisc {
            #expect(game.retroAchievementsHash.count == 32)
            #expect(game.retroAchievementsHash.unicodeScalars.allSatisfy { hex.contains($0) })
        }
        #expect(Game.x1.retroAchievementsHash == "df1cc0c8c8c4b61e3b834cc03366611c")
        #expect(Game.x2.retroAchievementsHash == "67905b989b00046db06df3434ed79f04")
        #expect(Game.x3.retroAchievementsHash == "cfe8c11f0dce19e4fa5f3fd75775e47c")
    }
}
