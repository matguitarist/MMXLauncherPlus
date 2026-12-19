import CryptoKit
import Foundation

/// Checks the player's own PlayStation disc (.chd, .cue with its .bin, or .bin) against the one its port is made for, and
/// unpacks a CHD once: from a CHD, the port spends 49 seconds reading the whole disc before each start, from a .bin 8.
///
/// The ports generate their code from one exact disc, so the raw 2352-byte sectors have to match, never the CHD file itself.
public enum DiscCheck {
    public static let extensions: Set<String> = ["chd", "cue", "bin", "img"]

    /// Mega Man X6 (USA) v1.0, which many collections hold, also under the name "(Rev 1)". The port needs v1.1.
    static let x6FirstRevision = "62a6eb0d47b69cd8f7f8bf50b789d4fbd3471843445efd0a94a243451c024851"

    /// Reads the whole disc, about 10 seconds for a CHD: never on the main thread. With `discs`, a CHD that matches is left
    /// unpacked there. The player's file is only read.
    public static func verify(
        url: URL,
        discs: URL? = nil,
        expectedHashes: [Game: String]? = nil
    ) throws(ROMCheck.Problem) -> ROMCheck.VerifiedROM {
        let (volume, kind) = try open(url)
        guard let boot = volume.bootFile else { throw .notDisc }
        guard let game = Game.allCases.first(where: { $0.bootFile == boot }) else { throw .otherDisc(serial: serial(boot)) }
        guard volume.isRaw else { throw .discNotRaw }

        let partial = kind == .chd ? try discs.map { root throws(ROMCheck.Problem) in try Partial(game, in: root, size: volume.size) } : nil
        defer { partial?.discard() }
        var hash = SHA256()
        var done: UInt64 = 0
        let step: UInt64 = 1024 * DiscVolume.sectorSize
        while done < volume.size {
            guard let data = volume.raw(done, Int(min(step, volume.size - done))), !data.isEmpty else { throw .unreadable }
            hash.update(data: data)
            try partial?.write(data)
            done += UInt64(data.count)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest == (expectedHashes?[game] ?? game.expectedSHA256) else {
            throw .wrongDisc(game, sha256: digest, isFirstRevision: digest == x6FirstRevision)
        }
        try partial?.finish()
        return ROMCheck.VerifiedROM(url: url, game: game, kind: kind, sha256: digest, crc32: game.expectedCRC32, hasCopierHeader: false)
    }

    /// The disc as the ports take it: the player's own .cue or .bin, or the unpacked copy of a CHD, made again if it's gone.
    public static func playable(_ url: URL, kind: ROMCheck.Kind, game: Game, sha256: String, discs: URL) throws(GameLaunch.ROMProblem) -> URL {
        if kind == .chd, let cue = unpacked(game, in: discs) { return cue }
        guard FileManager.default.fileExists(atPath: url.path) else { throw .missing }
        if kind == .chd {
            do { _ = try verify(url: url, discs: discs, expectedHashes: [game: sha256]) } catch {
                switch error {
                case .noSpace, .cannotWrite: throw .unwritable
                default: throw .changed
                }
            }
            guard let cue = unpacked(game, in: discs) else { throw .unwritable }
            return cue
        }
        // The port checks every byte itself; this catches a .bin that went missing or was replaced by another disc.
        do {
            let (volume, _) = try open(url)
            guard volume.bootFile == game.bootFile, volume.isRaw, volume.size == game.expectedSize.map(UInt64.init) ?? volume.size else { throw ROMCheck.Problem.unreadable }
        } catch ROMCheck.Problem.binMissing {
            throw .missing
        } catch {
            throw .changed
        }
        return url
    }

    /// The game's program on the disc, which the port's code is generated from.
    public static func bootProgram(of url: URL, game: Game) throws(ROMCheck.Problem) -> Data {
        let (volume, _) = try open(url)
        guard let name = game.bootFile, let entry = volume.file(name), let data = volume.read(entry, limit: 4 * 1024 * 1024),
              data.prefix(8) == Data("PS-X EXE".utf8)
        else { throw .notDisc }
        return data
    }

    // MARK: Unpacked CHDs

    static func folder(_ game: Game, in discs: URL) -> URL {
        discs.appending(path: game.rawValue, directoryHint: .isDirectory)
    }

    /// The unpacked copy's .cue, when its .bin is there too. The .bin gets its name only once it matched.
    public static func unpacked(_ game: Game, in discs: URL) -> URL? {
        let folder = folder(game, in: discs)
        let cue = folder.appending(path: "\(game.romTitle).cue")
        let files = [cue, folder.appending(path: "\(game.romTitle).bin")]
        return files.allSatisfy { FileManager.default.fileExists(atPath: $0.path) } ? cue : nil
    }

    public static func removeUnpacked(_ game: Game, in discs: URL) {
        try? FileManager.default.removeItem(at: folder(game, in: discs))
    }

    private static func open(_ url: URL) throws(ROMCheck.Problem) -> (DiscVolume, ROMCheck.Kind) {
        if url.pathExtension.lowercased() == "cue" {
            let sheet = try CueSheet(url)
            guard FileManager.default.fileExists(atPath: sheet.image.path) else { throw .binMissing(sheet.image.lastPathComponent) }
            return (try DiscVolume(sheet.image, offset: sheet.offset), .cue)
        }
        guard let handle = try? FileHandle(forReadingFrom: url) else { throw .unreadable }
        let magic = try? handle.read(upToCount: 8)
        try? handle.close()
        if magic == CHDImage.magic { return (try DiscVolume(chd: CHDImage(url)), .chd) }
        return (try DiscVolume(url, offset: 0), .bin)
    }

    /// "SLUS_005.61" as printed on the disc: "SLUS-00561".
    private static func serial(_ boot: String) -> String {
        boot.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: "_", with: "-")
    }

    /// The copy being unpacked, beside its final name until the whole disc matched.
    private final class Partial {
        private let game: Game
        private let folder: URL
        private let file: URL
        private let output: FileHandle

        init(_ game: Game, in discs: URL, size: UInt64) throws(ROMCheck.Problem) {
            let fm = FileManager.default
            self.game = game
            folder = DiscCheck.folder(game, in: discs)
            do { try fm.createDirectory(at: folder, withIntermediateDirectories: true) } catch { throw .cannotWrite }
            // The larger of the two figures: the first counts what macOS can clear, but is 0 on some external disks.
            let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            let free = [values?.volumeAvailableCapacityForImportantUsage, values?.volumeAvailableCapacity.map(Int64.init)].compactMap(\.self).max()
            if let free, free < Int64(size) { throw .noSpace(Int64(size)) }
            file = folder.appending(path: "unpacking-\(UUID().uuidString).part")
            guard fm.createFile(atPath: file.path, contents: nil), let handle = try? FileHandle(forWritingTo: file) else { throw .cannotWrite }
            output = handle
        }

        func write(_ data: Data) throws(ROMCheck.Problem) {
            do { try output.write(contentsOf: data) } catch { throw .cannotWrite }
        }

        func finish() throws(ROMCheck.Problem) {
            let fm = FileManager.default
            let bin = folder.appending(path: "\(game.romTitle).bin")
            let cue = "FILE \"\(bin.lastPathComponent)\" BINARY\n  TRACK 01 MODE2/2352\n    INDEX 01 00:00:00\n"
            do {
                try output.close()
                if fm.fileExists(atPath: bin.path) { try fm.removeItem(at: bin) }
                try fm.moveItem(at: file, to: bin)
                try Data(cue.utf8).write(to: folder.appending(path: "\(game.romTitle).cue"), options: .atomic)
            } catch { throw .cannotWrite }
        }

        /// Removes what's left of a copy that didn't finish, and the folder when nothing else is in it.
        func discard() {
            try? output.close()
            try? FileManager.default.removeItem(at: file)
            rmdir(folder.path)
        }
    }
}
