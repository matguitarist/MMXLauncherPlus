import ArchiveKit
import CryptoKit
import Foundation
import zlib

/// Verifies the player's own SNES *Mega Man X* trilogy ROMs (`.sfc`, `.smc`, `.zip`, or `.7z`) in place.
/// Strips any optional 512-byte SMC copier header before computing SHA-256 and IEEE CRC32,
/// and reads the SNES LoROM internal header at `0x7FC0` to produce clear mismatch errors.
public enum ROMCheck {
    /// Storage format of a verified ROM.
    public enum Kind: String, Codable, Equatable, Sendable {
        case file
        case zip
        case sevenZip = "7z"
        /// PlayStation discs: a .cue with its .bin, a raw .bin, or a compressed .chd.
        case cue
        case bin
        case chd
    }

    /// Result of verifying a matching trilogy ROM.
    public struct VerifiedROM: Equatable, Sendable {
        public var url: URL
        public var game: Game
        public var kind: Kind
        public var member: String
        public var sha256: String
        public var crc32: UInt32
        public var hasCopierHeader: Bool

        public init(
            url: URL,
            game: Game,
            kind: Kind,
            member: String = "",
            sha256: String,
            crc32: UInt32,
            hasCopierHeader: Bool
        ) {
            self.url = url
            self.game = game
            self.kind = kind
            self.member = member
            self.sha256 = sha256
            self.crc32 = crc32
            self.hasCopierHeader = hasCopierHeader
        }

        /// Uppercase 8-character hexadecimal CRC32.
        public var crc32Hex: String {
            String(format: "%08X", crc32)
        }

        /// First 8 characters of the lowercase SHA-256 digest.
        public var shortSHA256: String {
            String(sha256.prefix(8))
        }
    }

    /// Why a candidate Mega Man X ROM did not match the expected release hash.
    public enum MismatchReason: Equatable, Sendable {
        case otherRevision
        case otherRegion
        case patched
    }

    /// Why a file could not be verified as a supported Mega Man X trilogy ROM.
    public enum Problem: Error, Equatable, Sendable {
        case notROM
        case unreadable
        case archiveWithoutROM
        case archiveWithSeveralROMs
        case wrongSize
        case otherGame(title: String, sha256: String, crc32: UInt32)
        case wrongRevisionOrPatched(game: Game, title: String, sha256: String, crc32: UInt32, reason: MismatchReason)
        /// A PlayStation disc in a .zip or .7z: the port reads the disc while playing, so it has to be unpacked.
        case discArchive
        case notDisc
        case badCue
        /// The .cue names a .bin that isn't there.
        case binMissing(String)
        /// 2048-byte sectors, as in an .iso or a CHD made from one. The ports need the raw sectors.
        case discNotRaw
        /// Another PlayStation game, or another region of these.
        case otherDisc(serial: String)
        /// The right game, but another revision or a changed copy.
        case wrongDisc(Game, sha256: String, isFirstRevision: Bool)
        /// Unpacking a CHD needs this many bytes.
        case noSpace(Int64)
        case cannotWrite

        /// The trilogy game recognized from the SNES internal header, when applicable.
        public var recognizedGame: Game? {
            switch self {
            case .wrongRevisionOrPatched(let game, _, _, _, _), .wrongDisc(let game, _, _):
                game
            default:
                nil
            }
        }
    }

    /// Parsed SNES internal cartridge header (`0x7FC0` LoROM or `0xFFC0` HiROM).
    public struct SNESHeader: Equatable, Sendable {
        public var title: String
        public var country: UInt8
        public var version: UInt8
        public var isChecksumValid: Bool

        init(body: Data.SubSequence, at offset: Int) {
            let start = body.startIndex + offset
            guard body.count >= offset + 0x20 else {
                title = ""
                country = 0
                version = 0
                isChecksumValid = false
                return
            }
            let titleBytes = body[start..<(start + 21)]
            let ascii = titleBytes.map { (0x20...0x7E).contains($0) ? $0 : 0x20 }
            title = String(decoding: ascii, as: UTF8.self).trimmingCharacters(in: .whitespaces)
            country = body[start + 0x19]
            version = body[start + 0x1B]
            let complement = UInt16(body[start + 0x1C]) | (UInt16(body[start + 0x1D]) << 8)
            let checksum = UInt16(body[start + 0x1E]) | (UInt16(body[start + 0x1F]) << 8)
            isChecksumValid = (complement ^ checksum) == 0xFFFF && !title.isEmpty
        }
    }

    public static let romExtensions: Set<String> = ["sfc", "smc"]
    /// Maximum supported SNES ROM size (8 MiB + 512-byte copier header).
    public static let maxBytes = 8 * 1024 * 1024 + 512

    /// Default expected SHA-256 digests keyed by game.
    public static var defaultExpectedHashes: [Game: String] {
        Dictionary(uniqueKeysWithValues: Game.allCases.map { ($0, $0.expectedSHA256) })
    }

    /// Verifies a `.sfc`, `.smc`, `.zip`, or `.7z` file at `url` without copying it permanently, or a PlayStation disc
    /// with `DiscCheck`, which unpacks a matching CHD into `discs`.
    ///
    /// Matches against all supported trilogy games (`X1`, `X2`, `X3`) so cross-game drops are
    /// detected cleanly; `expectedGame` provides context when diagnosing mismatches.
    public static func verify(
        url: URL,
        expectedGame: Game? = nil,
        expectedHashes: [Game: String]? = nil,
        discs: URL? = nil
    ) async throws(Problem) -> VerifiedROM {
        let hashes = expectedHashes ?? defaultExpectedHashes
        let ext = url.pathExtension.lowercased()
        if DiscCheck.extensions.contains(ext) {
            return try DiscCheck.verify(url: url, discs: discs, expectedHashes: hashes)
        }

        if romExtensions.contains(ext) {
            guard let size = fileSize(url) else { throw .unreadable }
            guard size <= maxBytes else { throw .wrongSize }
            guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { throw .unreadable }
            let result = try verify(data: data, expectedGame: expectedGame, expectedHashes: hashes)
            return VerifiedROM(
                url: url,
                game: result.game,
                kind: .file,
                member: "",
                sha256: result.sha256,
                crc32: result.crc32,
                hasCopierHeader: result.hasCopierHeader
            )
        }

        let kind: Kind
        switch ext {
        case "zip": kind = .zip
        case "7z": kind = .sevenZip
        default: throw expectedGame?.isDisc == true ? .notDisc : .notROM
        }
        if expectedGame?.isDisc == true { throw .discArchive }

        let (member, data) = try await readSingleROM(from: url, kind: kind)
        let result = try verify(data: data, expectedGame: expectedGame, expectedHashes: hashes)
        return VerifiedROM(
            url: url,
            game: result.game,
            kind: kind,
            member: member,
            sha256: result.sha256,
            crc32: result.crc32,
            hasCopierHeader: result.hasCopierHeader
        )
    }

    /// Verifies raw ROM bytes (with or without a 512-byte SMC copier header).
    public static func verify(
        data: Data,
        expectedGame: Game? = nil,
        expectedHashes: [Game: String]? = nil
    ) throws(Problem) -> VerifiedROM {
        let hashes = expectedHashes ?? defaultExpectedHashes
        let hasCopierHeader = data.count % 1024 == 512
        let body = hasCopierHeader ? data.dropFirst(512) : data[...]

        guard body.count >= 256 * 1024, body.count <= 8 * 1024 * 1024, body.count % (32 * 1024) == 0 else {
            throw .wrongSize
        }

        let digest = sha256(of: body)
        let crc = crc32(of: body)

        // Check expectedGame first if provided, then fall through to all trilogy games for cross-game detection.
        let orderedGames: [Game] = if let expectedGame {
            [expectedGame] + Game.allCases.filter { $0 != expectedGame }
        } else {
            Game.allCases
        }

        if let matchedGame = orderedGames.first(where: { hashes[$0] == digest }) {
            return VerifiedROM(
                url: URL(fileURLWithPath: "/dev/null"),
                game: matchedGame,
                kind: .file,
                member: "",
                sha256: digest,
                crc32: crc,
                hasCopierHeader: hasCopierHeader
            )
        }

        let lorom = SNESHeader(body: body, at: 0x7FC0)
        if let trilogyGame = trilogyGame(forInternalTitle: lorom.title) {
            let reason = classifyMismatch(header: lorom, game: trilogyGame)
            throw .wrongRevisionOrPatched(
                game: trilogyGame,
                title: lorom.title,
                sha256: digest,
                crc32: crc,
                reason: reason
            )
        }

        if lorom.isChecksumValid {
            throw .otherGame(title: lorom.title, sha256: digest, crc32: crc)
        }

        let hirom = SNESHeader(body: body, at: 0xFFC0)
        if hirom.isChecksumValid {
            throw .otherGame(title: hirom.title, sha256: digest, crc32: crc)
        }

        throw .notROM
    }

    /// Reads the 21-byte SNES LoROM internal header title at offset `0x7FC0` after optional copier header stripping.
    public static func readLoROMTitle(from data: Data) -> String {
        let hasCopierHeader = data.count % 1024 == 512
        let body = hasCopierHeader ? data.dropFirst(512) : data[...]
        return SNESHeader(body: body, at: 0x7FC0).title
    }

    /// Lowercase SHA-256 hex digest of `data`.
    public static func sha256(of data: some DataProtocol) -> String {
        var hasher = SHA256()
        for region in data.regions {
            region.withUnsafeBytes { hasher.update(data: $0) }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// IEEE CRC32 checksum of `data` via `zlib`.
    public static func crc32(of data: some DataProtocol) -> UInt32 {
        var crc: uLong = zlib.crc32(0, nil, 0)
        for region in data.regions {
            region.withUnsafeBytes { raw in
                guard let base = raw.bindMemory(to: Bytef.self).baseAddress else { return }
                crc = zlib.crc32(crc, base, uInt(raw.count))
            }
        }
        return UInt32(truncatingIfNeeded: crc)
    }

    private static func readSingleROM(from url: URL, kind: Kind) async throws(Problem) -> (String, Data) {
        let entries: [String]
        do {
            entries = switch kind {
            case .file, .cue, .bin, .chd: []
            case .zip: try Zip.names(url)
            case .sevenZip: try await AnyArchive.names(url)
            }
        } catch {
            throw .unreadable
        }

        let romEntries = entries.filter { entry in
            guard !entry.hasSuffix("/"), !entry.hasPrefix("__MACOSX/") else { return false }
            let ext = (entry as NSString).pathExtension.lowercased()
            return romExtensions.contains(ext)
        }

        guard !romEntries.isEmpty else { throw .archiveWithoutROM }
        guard romEntries.count == 1 else { throw .archiveWithSeveralROMs }

        let member = romEntries[0]
        do {
            let data: Data = switch kind {
            case .file, .cue, .bin, .chd: try Data(contentsOf: url, options: .mappedIfSafe)
            case .zip: try await Zip.read(member, from: url, limit: maxBytes)
            case .sevenZip: try await AnyArchive.read(member, from: url, limit: maxBytes)
            }
            return (member, data)
        } catch ArchiveError.tooLarge {
            throw .wrongSize
        } catch {
            throw .unreadable
        }
    }

    private static func trilogyGame(forInternalTitle title: String) -> Game? {
        switch title.uppercased() {
        case "MEGAMAN X", "ROCKMAN X": .x1
        case "MEGAMAN X2", "ROCKMAN X2": .x2
        case "MEGAMAN X3", "ROCKMAN X3": .x3
        default: nil
        }
    }

    private static func classifyMismatch(header: SNESHeader, game: Game) -> MismatchReason {
        if !header.isChecksumValid {
            return .patched
        }
        if header.title.uppercased().hasPrefix("ROCKMAN") || header.country != 1 {
            return .otherRegion
        }
        if game == .x1, header.version == 0 {
            return .otherRevision
        }
        return .patched
    }

    private static func fileSize(_ url: URL) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue
    }
}
