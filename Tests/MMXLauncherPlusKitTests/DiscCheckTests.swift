import Foundation
import Testing
@testable import MMXLauncherPlusKit

@Suite("PlayStation discs")
struct DiscCheckTests {
    let folder: TestFolder
    var discs: URL { folder.url.appending(path: "Discs", directoryHint: .isDirectory) }
    init() throws { folder = try TestFolder() }

    func write(_ data: Data, _ name: String) throws -> URL {
        let file = folder.url.appending(path: name)
        try data.write(to: file)
        return file
    }

    /// The made-up discs, accepted as if they were the real ones.
    func hashes(_ raw: Data, _ game: Game = .x4) -> [Game: String] { [game: ROMCheck.sha256(of: raw)] }

    func problem(_ url: URL, expecting: [Game: String]? = nil) async -> ROMCheck.Problem? {
        do throws(ROMCheck.Problem) {
            _ = try await ROMCheck.verify(url: url, expectedGame: .x4, expectedHashes: expecting, discs: discs)
            return nil
        } catch { return error }
    }

    @Test("A .chd, a .cue and a .bin of the same disc all match, and only the CHD is unpacked")
    func acceptsEachFormat() async throws {
        let raw = TestDisc.raw(TestDisc.x4)
        let bin = try write(raw, "disc.bin")
        let cue = try folder.write(TestDisc.cue(bin: "disc.bin"), to: "disc.cue")
        for (url, kind) in [(bin, ROMCheck.Kind.bin), (cue, .cue)] {
            let rom = try await ROMCheck.verify(url: url, expectedGame: .x5, expectedHashes: hashes(raw), discs: discs)
            #expect(rom.game == .x4 && rom.kind == kind && rom.url == url)
        }
        #expect(DiscCheck.unpacked(.x4, in: discs) == nil)

        let chd = try write(TestDisc.chd(raw), "disc.chd")
        #expect(try await ROMCheck.verify(url: chd, expectedHashes: hashes(raw), discs: discs).kind == .chd)
        let unpacked = try #require(DiscCheck.unpacked(.x4, in: discs))
        #expect(try Data(contentsOf: unpacked.deletingPathExtension().appendingPathExtension("bin")) == raw)
        #expect(try DiscCheck.verify(url: unpacked, expectedHashes: hashes(raw)).game == .x4)
        #expect(try DiscCheck.bootProgram(of: chd, game: .x4) == Data("PS-X EXE and its code".utf8))
    }

    @Test("Says why a disc is refused, and leaves nothing half-unpacked")
    func refusals() async throws {
        let raw = TestDisc.raw(TestDisc.x4)
        let digest = ROMCheck.sha256(of: raw)
        let chd = try write(TestDisc.chd(raw), "x4.chd")
        #expect(await problem(chd) == .wrongDisc(.x4, sha256: digest, isFirstRevision: false))
        #expect(await problem(try write(TestDisc.raw(TestDisc.other), "other.bin")) == .otherDisc(serial: "SLES-02558"))
        #expect(await problem(try write(TestDisc.iso(TestDisc.x4), "x4.img")) == .discNotRaw)
        #expect(await problem(try write(TestDisc.chd(raw, type: "MODE1"), "mode1.chd")) == .discNotRaw)
        #expect(await problem(try write(TestDisc.chd(raw).prefix(60_000), "cut.chd"), expecting: hashes(raw)) != nil)
        #expect(await problem(try write(Data(count: 60_000), "zero.bin")) == .notDisc)
        #expect(await problem(try folder.write(TestDisc.cue(bin: "gone.bin"), to: "gone.cue")) == .binMissing("gone.bin"))
        #expect(await problem(try write(Data("PK".utf8), "x4.zip")) == .discArchive)
        #expect(!FileManager.default.fileExists(atPath: discs.appending(path: "x4").path))
    }

    @Test("X6 v1.0 is told apart from a changed copy")
    func firstRevisionOfX6() {
        #expect(DiscCheck.x6FirstRevision != Game.x6.expectedSHA256 && DiscCheck.x6FirstRevision.count == 64)
    }

    @Test("A CHD's unpacked copy is made again when it's gone, from the same CHD only")
    func unpacksAgain() async throws {
        let raw = TestDisc.raw(TestDisc.x4), digest = ROMCheck.sha256(of: raw)
        let chd = try write(TestDisc.chd(raw), "x4.chd")
        func playable() throws(GameLaunch.ROMProblem) -> URL { try DiscCheck.playable(chd, kind: .chd, game: .x4, sha256: digest, discs: discs) }
        let first = try playable()
        DiscCheck.removeUnpacked(.x4, in: discs)
        #expect(DiscCheck.unpacked(.x4, in: discs) == nil)
        #expect(try playable() == first)
        // The unpacked copy is enough to play, with the CHD on a disk that isn't connected.
        try FileManager.default.removeItem(at: chd)
        #expect(try playable() == first)
        DiscCheck.removeUnpacked(.x4, in: discs)
        #expect(throws: GameLaunch.ROMProblem.missing) { try playable() }
        _ = try write(TestDisc.chd(TestDisc.raw(TestDisc.x5)), "x4.chd")
        #expect(throws: GameLaunch.ROMProblem.changed) { try playable() }
    }

    /// Damaged headers, maps and metadata must never crash the check.
    @Test("Damaged CHDs are refused, never a crash")
    func survivesDamagedCHDs() throws {
        let good = TestDisc.chd(TestDisc.raw(TestDisc.x4))
        for _ in 0..<300 {
            var data = good
            for _ in 0..<4 { data[Int.random(in: 16..<260)] = UInt8.random(in: 0...255) }
            _ = try? DiscCheck.verify(url: try write(data, "damaged.chd"), discs: discs)
        }
    }

    @Test("A PlayStation profile keeps its cards, settings and mods through a rebuild; X5 starts without split-screen co-op")
    func rebuildKeepsPlayerFiles() throws {
        let fm = FileManager.default
        let sources = folder.url.appending(path: "src"), build = folder.url.appending(path: "build")
        for (root, name) in [(build, "MegaManX5Recomp"), (build, "bios/openbios.bin"), (build, "assets/a"), (build, "mods/bundled/m/manifest.toml"),
                             (sources, "packaging/release/game.toml"), (sources, "packaging/release/input.ini")] {
            let file = root.appending(path: name)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("new".utf8).write(to: file)
        }
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: build.appending(path: "MegaManX5Recomp").path)
        let built = try GameBuilder.stageDiscGame(recipe: .x5, sources: sources, build: build, into: folder.url.appending(path: "staged"))
        let profile = folder.url.appending(path: "profile")
        let game = try ProfileBuilder.install(built: built, into: profile)
        func text(_ name: String) -> String? { try? String(contentsOf: game.appending(path: name), encoding: .utf8) }
        #expect(text("mods/state.toml")?.contains("\"mmx5.coop\"\nid = \"coop\"\nenabled = false") == true)
        #expect(ProfileBuilder.integrity(of: profile, game: .x5).missing.isEmpty)

        let mine = ["saves/card1.mcd", "settings.toml", "keybinds.ini", "input.ini", "mods/state.toml", "mods/installed/a/manifest.toml"]
        for name in mine {
            let file = game.appending(path: name)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("mine".utf8).write(to: file)
        }
        for name in ["game.toml", "mods/bundled/m/manifest.toml"] { try Data("old".utf8).write(to: game.appending(path: name)) }
        try ProfileBuilder.update(built: built, in: profile)
        for name in mine { #expect(text(name) == "mine", "\(name)") }
        #expect(text("game.toml") == "new" && text("mods/bundled/m/manifest.toml") == "new")
        #expect(ProfileBuilder.hasSaves(in: game))
    }

    @Test("The PlayStation ports start on their disc, or on their own menu")
    func arguments() {
        let disc = URL(fileURLWithPath: "/tmp/a b.cue")
        #expect(GameLaunch.discArguments(disc: disc, menu: false) == ["--no-launcher", "--game", "game.toml", "--disc", "/tmp/a b.cue"])
        #expect(GameLaunch.discArguments(disc: disc, menu: true).first == "--launcher")
    }
}
