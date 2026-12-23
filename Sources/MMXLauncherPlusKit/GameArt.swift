import CoreGraphics
import Foundation
import LauncherKit
import PictureKit

public typealias GameArt = LauncherKit.GameArt

public extension GameArt {
    /// Where front-ends keep Super Nintendo and PlayStation media in the player's home folder.
    static func standardRoots(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> [URL] {
        standardRoots(
            systems: ["snes", "psx"],
            retroArchSystems: [
                "Nintendo - Super Nintendo Entertainment System",
                "Sony - PlayStation",
            ],
            home: home
        )
    }

    static func names(for game: Game, romFile: String?) -> [String] {
        candidateNames(romFiles: romFile.map { [$0] } ?? [], releaseNames: game.releaseNames)
    }

    static func find(for game: Game, romFile: String?, in roots: [URL]) -> GameArt {
        find(
            romFiles: romFile.map { [$0] } ?? [],
            releaseNames: game.releaseNames,
            in: roots,
            imageExtensions: PictureFile.imageExtensions
        )
    }

    static func image(at url: URL, maxPixels: Int) -> CGImage? {
        Pictures.thumbnail(at: url, maxPixels: maxPixels)
    }
}
