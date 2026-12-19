import ArchiveKit
import Foundation
import LauncherKit
import Testing
@testable import MMXLauncherPlusKit

@Suite("ModState & Donor ROM Wiring")
struct ModStateTests {
    @Test("Missing state.toml returns empty sharedResources and ignores nil-only writes")
    func missingFileAndNilOnlyWrite() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-modstate-missing-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = ModState.file(in: dir)
        #expect(ModState.sharedResources(in: url).isEmpty)

        try ModState.setSharedResources(["megaman-x.source.x2": nil], in: url)
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }

    @Test("Creates a new state.toml with [[shared_resource]] blocks")
    func createsNewStateToml() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-modstate-create-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = ModState.file(in: dir)
        try ModState.setSharedResources([
            "megaman-x.source.x2": "/Users/player/ROMs/Mega Man X2 (USA).sfc",
            "megaman-x.source.x3": "/Users/player/ROMs/Mega Man X3 (USA).sfc",
        ], in: url)

        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.contains("[[shared_resource]]"))
        #expect(text.contains("id = \"megaman-x.source.x2\""))
        #expect(text.contains("id = \"megaman-x.source.x3\""))

        let read = ModState.sharedResources(in: url)
        #expect(read == [
            "megaman-x.source.x2": "/Users/player/ROMs/Mega Man X2 (USA).sfc",
            "megaman-x.source.x3": "/Users/player/ROMs/Mega Man X3 (USA).sfc",
        ])
    }

    @Test("Updates existing [[shared_resource]] in place without clobbering [mods], [[package]], comments, or blank lines")
    func updatesInPlacePreservingOtherSections() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-modstate-preserve-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir.appending(path: "mods/preloaded", directoryHint: .isDirectory), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = ModState.file(in: dir)
        let original = """
        # snesrecomp preloaded mod state
        [mods]
        enabled = [
          "megaman-x.enhancement.password-save",
          "megaman-x.character.zero",
        ]
        # Keep this mod note

        [[package]]
        key = "not-a-shared-resource"
        path = "/should/stay/untouched"

        [[shared_resource]]
        # Existing X2 donor entry
        key = "megaman-x.source.x2"
        path = "/old/mmx2.sfc" # inline comment

        [[package]]
        id = "megaman-x.weapons.x3"
        enabled = true
        """
        try original.write(to: url, atomically: true, encoding: .utf8)

        try ModState.setSharedResources([
            "megaman-x.source.x2": "/Volumes/Game Drive/ROMs/mmx2.sfc",
            "megaman-x.source.x3": "/Volumes/Game Drive/ROMs/mmx3.sfc",
        ], in: url)

        let updated = try String(contentsOf: url, encoding: .utf8)
        #expect(updated.contains("# snesrecomp preloaded mod state"))
        #expect(updated.contains("\"megaman-x.enhancement.password-save\","))
        #expect(updated.contains("# Keep this mod note"))
        #expect(updated.contains("key = \"not-a-shared-resource\""))
        #expect(updated.contains("path = \"/should/stay/untouched\""))
        #expect(updated.contains("# Existing X2 donor entry"))
        #expect(updated.contains("path = \"/Volumes/Game Drive/ROMs/mmx2.sfc\" # inline comment"))
        #expect(updated.contains("id = \"megaman-x.weapons.x3\""))

        let read = ModState.sharedResources(in: url)
        #expect(read == [
            "megaman-x.source.x2": "/Volumes/Game Drive/ROMs/mmx2.sfc",
            "megaman-x.source.x3": "/Volumes/Game Drive/ROMs/mmx3.sfc",
        ])
    }

    @Test("Clears entries with nil while keeping unrelated sections and remaining shared resources")
    func clearsWithNilCleanly() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-modstate-clear-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir.appending(path: "mods/preloaded", directoryHint: .isDirectory), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = ModState.file(in: dir)
        let original = """
        [mods]
        enabled = ["zero"]

        [[shared_resource]]
        key = "megaman-x.source.x2"
        path = "/tmp/RunROM/rom-123/mmx2.sfc"

        [[shared_resource]]
        key = "megaman-x.source.x3"
        path = "/Users/player/ROMs/mmx3.sfc"

        [[package]]
        id = "zero"
        """
        try original.write(to: url, atomically: true, encoding: .utf8)

        try ModState.setSharedResources(["megaman-x.source.x2": nil], in: url)

        let updated = try String(contentsOf: url, encoding: .utf8)
        #expect(!updated.contains("megaman-x.source.x2"))
        #expect(!updated.contains("rom-123"))
        #expect(updated.contains("[mods]\nenabled = [\"zero\"]"))
        #expect(updated.contains("[[package]]\nid = \"zero\""))
        #expect(!updated.contains("\n\n\n"))

        let read = ModState.sharedResources(in: url)
        #expect(read == ["megaman-x.source.x3": "/Users/player/ROMs/mmx3.sfc"])
    }

    @Test("Escapes backslashes, quotes, control chars, and spaces in TOML string values")
    func escapesSpecialCharactersInPaths() throws {
        let dir = URL(fileURLWithPath: "/tmp/mmx-modstate-escape-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = ModState.file(in: dir)
        let trickyPath = #"/Users/player/My "Special"\ROMs (USA)\mmx2\tcopy.sfc"#
        try ModState.setSharedResources(["megaman-x.source.x2": trickyPath], in: url)

        let raw = try String(contentsOf: url, encoding: .utf8)
        #expect(raw.contains(#"path = "/Users/player/My \"Special\"\\ROMs (USA)\\mmx2\\tcopy.sfc""#))

        let parsed = ModState.sharedResources(in: url)
        #expect(parsed["megaman-x.source.x2"] == trickyPath)

        // Also reads TOML literal strings ('...')
        let literalToml = """
        [[shared_resource]]
        key = 'megaman-x.source.x3'
        path = '/Users/player/ROMs/C:\\Literal\\mmx3.sfc'
        """
        #expect(ModState.sharedResources(in: literalToml) == [
            "megaman-x.source.x3": #"/Users/player/ROMs/C:\Literal\mmx3.sfc"#,
        ])
    }

    @Test("Donor ROM launch wiring unpacks archived ROMs to mode-700 TemporaryROM, restores temp paths on exit, and cleans crash leftovers")
    func donorLaunchWiringAndCleanup() async throws {
        let fm = FileManager.default
        let root = URL(fileURLWithPath: "/tmp/mmx-donor-wiring-\(UUID().uuidString)", isDirectory: true)
        let profilesRoot = root.appending(path: "Profiles", directoryHint: .isDirectory)
        let profileDir = profilesRoot.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        let gameDir = GameLaunch.gameDirectory(in: profileDir)
        let runROM = root.appending(path: "RunROM", directoryHint: .isDirectory)
        try fm.createDirectory(at: gameDir.appending(path: "mods/preloaded", directoryHint: .isDirectory), withIntermediateDirectories: true)
        try fm.createDirectory(at: runROM, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let stateURL = ModState.file(in: gameDir)
        try """
        [mods]
        enabled = ["megaman-x.character.zero", "megaman-x.weapons.x2"]
        """.write(to: stateURL, atomically: true, encoding: .utf8)

        let x2Data = Data(repeating: 0x22, count: 256 * 1024)
        let x2SHA = ROMCheck.sha256(of: x2Data)
        let x2Sfc = root.appending(path: "mmx2.sfc")
        let x2Zip = root.appending(path: "mmx2.zip")
        try x2Data.write(to: x2Sfc)
        _ = try await Zip.pack(files: [x2Sfc], to: x2Zip)

        let x3Data = Data(repeating: 0x33, count: 256 * 1024)
        let x3SHA = ROMCheck.sha256(of: x3Data)
        let x3Sfc = root.appending(path: "mmx3.sfc")
        try x3Data.write(to: x3Sfc)

        let x2Donor = GameLaunch.ROM(url: x2Zip, game: .x2, kind: .zip, member: "mmx2.sfc", sha256: x2SHA)
        let x3Donor = GameLaunch.ROM(url: x3Sfc, game: .x3, kind: .file, sha256: x3SHA)

        let session = try await GameLaunch.prepareDonorROMs([x2Donor, x3Donor], for: .x1, in: gameDir, temporaryRoot: runROM)
        let during = ModState.sharedResources(in: stateURL)

        let wiredX2 = try #require(during["megaman-x.source.x2"])
        #expect(GameLaunch.isPath(wiredX2, inside: runROM))
        #expect(fm.fileExists(atPath: wiredX2))
        let tempFolder = URL(fileURLWithPath: wiredX2).deletingLastPathComponent()
        let perms = (try fm.attributesOfItem(atPath: tempFolder.path)[.posixPermissions] as? NSNumber)?.intValue
        #expect(perms == 0o700)

        #expect(during["megaman-x.source.x3"] == x3Sfc.path)

        // Exit cleanup removes temp folder and clears temp entry, while preserving plain .sfc entry and [mods].
        session.cleanup(in: gameDir)
        #expect(!fm.fileExists(atPath: tempFolder.path))

        let afterExit = ModState.sharedResources(in: stateURL)
        #expect(afterExit["megaman-x.source.x2"] == nil)
        #expect(afterExit["megaman-x.source.x3"] == x3Sfc.path)

        // Simulate crash with previous persistent X2 path and leftover RunROM folder.
        let persistentX2 = "/Users/player/ROMs/persistent-mmx2.sfc"
        try ModState.setSharedResources(["megaman-x.source.x2": persistentX2], in: stateURL)
        let session2 = try await GameLaunch.prepareDonorROMs([x2Donor], for: .x1, in: gameDir, temporaryRoot: runROM)
        let during2 = ModState.sharedResources(in: stateURL)
        #expect(GameLaunch.isPath(try #require(during2["megaman-x.source.x2"]), inside: runROM))

        // Normal exit restores previous persistent X2 path.
        session2.cleanup(in: gameDir)
        #expect(ModState.sharedResources(in: stateURL)["megaman-x.source.x2"] == persistentX2)

        // Crash recovery clears dangling RunROM path and deletes leftover temp folders on next startup.
        let crashedROM = try TemporaryROM.write(x2Data, name: "mmx2.sfc", root: runROM)
        let crashedDir = try #require(crashedROM.folder)
        try ModState.setSharedResources(["megaman-x.source.x2": crashedROM.url.path], in: stateURL)

        GameLaunch.removeLeftoverDonorState(in: profilesRoot, temporaryRoot: runROM)
        GameLaunch.removeLeftoverROMs(in: runROM)

        #expect(ModState.sharedResources(in: stateURL)["megaman-x.source.x2"] == nil)
        #expect(!fm.fileExists(atPath: crashedDir.path))
    }

    /// The game's own file, as `save_state` in snesrecomp's `mod_runtime.cpp` writes it. It reads only `id`.
    @Test("Donor entries use the game's own spelling, and an older launcher's `key` becomes `id`")
    func usesTheGamesFormat() {
        let game = """
        format_version = 1

        [[shared_resource]]
        id = "megaman-x.source.x3"
        path = "/ROMs/mmx3.sfc"

        [[package]]
        id = "megaman-x.armor"
        version = "0.1.0"

        """
        #expect(ModState.sharedResources(in: game) == ["megaman-x.source.x3": "/ROMs/mmx3.sfc"])
        let moved = ModState.updatingSharedResources(["megaman-x.source.x3": "/new/mmx3.sfc"], in: game)
        #expect(moved == game.replacingOccurrences(of: "/ROMs/mmx3.sfc", with: "/new/mmx3.sfc"))

        let old = "[[shared_resource]]\nkey = \"megaman-x.source.x2\"\npath = \"/ROMs/mmx2.sfc\"\n"
        #expect(ModState.sharedResources(in: old) == ["megaman-x.source.x2": "/ROMs/mmx2.sfc"])
        #expect(ModState.updatingSharedResources(["megaman-x.source.x2": "/ROMs/mmx2.sfc"], in: old)
            == "[[shared_resource]]\nid = \"megaman-x.source.x2\"\npath = \"/ROMs/mmx2.sfc\"\n")
    }
}
