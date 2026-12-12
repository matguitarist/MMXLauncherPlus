import ArchiveKit
import Foundation
import Testing
import zlib
@testable import MMXLauncherPlusKit

@Suite("ROMCheck")
struct ROMCheckTests {
    @Test("Verifies headerless ROM bytes and computes SHA-256 and IEEE CRC32")
    func headerlessMatch() throws {
        let rom = makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x1A)
        let hashes: [Game: String] = [.x1: ROMCheck.sha256(of: rom)]

        let result = try ROMCheck.verify(data: rom, expectedGame: .x1, expectedHashes: hashes)
        #expect(result.game == .x1)
        #expect(result.hasCopierHeader == false)
        #expect(result.sha256 == hashes[.x1])
        #expect(result.crc32 == expectedCRC32(rom))
        #expect(result.shortSHA256.count == 8)
        #expect(result.crc32Hex.count == 8)
    }

    @Test("Strips 512-byte SMC copier header before SHA-256 and CRC32 check")
    func stripsCopierHeader() throws {
        let headerless = makeSyntheticLoROM(title: "MEGAMAN X2", country: 1, version: 0, fill: 0x2B)
        let copierHeader = Data(repeating: 0xFE, count: 512)
        let headered = copierHeader + headerless
        #expect(headered.count % 1024 == 512)

        let hashes: [Game: String] = [.x2: ROMCheck.sha256(of: headerless)]

        let unheaderedResult = try ROMCheck.verify(data: headerless, expectedGame: .x2, expectedHashes: hashes)
        let headeredResult = try ROMCheck.verify(data: headered, expectedGame: .x2, expectedHashes: hashes)

        #expect(unheaderedResult.hasCopierHeader == false)
        #expect(headeredResult.hasCopierHeader == true)
        #expect(headeredResult.game == .x2)
        #expect(headeredResult.sha256 == unheaderedResult.sha256)
        #expect(headeredResult.crc32 == unheaderedResult.crc32)
    }

    @Test("Verifies plain .sfc and .smc files on disk without copying")
    func plainFileVerification() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let body = makeSyntheticLoROM(title: "MEGAMAN X3", country: 1, version: 0, fill: 0x3C)
        let smcData = Data(repeating: 0x55, count: 512) + body
        let sfcURL = dir.appending(path: "mmx3.sfc")
        let smcURL = dir.appending(path: "mmx3.smc")
        try body.write(to: sfcURL)
        try smcData.write(to: smcURL)

        let hashes: [Game: String] = [.x3: ROMCheck.sha256(of: body)]

        let plain = try await ROMCheck.verify(url: sfcURL, expectedGame: .x3, expectedHashes: hashes)
        #expect(plain.game == .x3)
        #expect(plain.kind == .file)
        #expect(plain.member == "")
        #expect(plain.hasCopierHeader == false)

        let headered = try await ROMCheck.verify(url: smcURL, expectedGame: .x3, expectedHashes: hashes)
        #expect(headered.game == .x3)
        #expect(headered.kind == .file)
        #expect(headered.hasCopierHeader == true)
        #expect(headered.sha256 == plain.sha256)
        #expect(headered.crc32 == plain.crc32)
    }

    @Test("Reads single .sfc or .smc out of a .zip archive in memory")
    func zipArchiveExtraction() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let body = makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x4D)
        let headered = Data(repeating: 0x01, count: 512) + body
        let romURL = dir.appending(path: "Mega Man X (USA) (Rev 1).smc")
        let zipURL = dir.appending(path: "mmx.zip")
        try headered.write(to: romURL)
        try await Zip.pack(files: [romURL], to: zipURL)

        let hashes: [Game: String] = [.x1: ROMCheck.sha256(of: body)]
        let verified = try await ROMCheck.verify(url: zipURL, expectedGame: .x1, expectedHashes: hashes)

        #expect(verified.game == .x1)
        #expect(verified.kind == .zip)
        #expect(verified.member == "Mega Man X (USA) (Rev 1).smc")
        #expect(verified.hasCopierHeader == true)
        #expect(verified.sha256 == hashes[.x1])
        #expect(verified.crc32 == expectedCRC32(body))
    }

    @Test("Rejects empty zip and multi-ROM zip archives")
    func zipArchiveErrors() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let txtURL = dir.appending(path: "readme.txt")
        try Data("hello".utf8).write(to: txtURL)
        let emptyZip = dir.appending(path: "no-rom.zip")
        try await Zip.pack(files: [txtURL], to: emptyZip)

        do {
            _ = try await ROMCheck.verify(url: emptyZip)
            Issue.record("Expected archiveWithoutROM")
        } catch {
            #expect(error == .archiveWithoutROM)
        }

        let rom1 = dir.appending(path: "a.sfc")
        let rom2 = dir.appending(path: "b.smc")
        try makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x10).write(to: rom1)
        try makeSyntheticLoROM(title: "MEGAMAN X2", country: 1, version: 0, fill: 0x20).write(to: rom2)
        let multiZip = dir.appending(path: "multi.zip")
        try await Zip.pack(files: [rom1, rom2], to: multiZip)

        do {
            _ = try await ROMCheck.verify(url: multiZip)
            Issue.record("Expected archiveWithSeveralROMs")
        } catch {
            #expect(error == .archiveWithSeveralROMs)
        }
    }

    @Test("Detects cross-game ROMs (X2 or X3 when expecting X1, and X1 when expecting X2)")
    func crossGameDetection() async throws {
        let x1 = makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x11)
        let x2 = makeSyntheticLoROM(title: "MEGAMAN X2", country: 1, version: 0, fill: 0x22)
        let x3 = makeSyntheticLoROM(title: "MEGAMAN X3", country: 1, version: 0, fill: 0x33)
        let hashes: [Game: String] = [
            .x1: ROMCheck.sha256(of: x1),
            .x2: ROMCheck.sha256(of: x2),
            .x3: ROMCheck.sha256(of: x3),
        ]

        let x2OnX1 = try ROMCheck.verify(data: x2, expectedGame: .x1, expectedHashes: hashes)
        #expect(x2OnX1.game == .x2)

        let x3OnX1 = try ROMCheck.verify(data: x3, expectedGame: .x1, expectedHashes: hashes)
        #expect(x3OnX1.game == .x3)

        let x1OnX2 = try ROMCheck.verify(data: x1, expectedGame: .x2, expectedHashes: hashes)
        #expect(x1OnX2.game == .x1)
    }

    @Test("Reports SNES LoROM internal header title, SHA-256, and CRC32 on revision/region/patch/game mismatch")
    func mismatchIncludesLoROMHeaderTitle() throws {
        let expectedX1 = makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x11)
        let hashes: [Game: String] = [.x1: ROMCheck.sha256(of: expectedX1)]

        // Wrong revision (X1 USA v1.0)
        let rev0 = makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 0, fill: 0x11)
        do {
            _ = try ROMCheck.verify(data: rev0, expectedGame: .x1, expectedHashes: hashes)
            Issue.record("Expected wrongRevisionOrPatched for v1.0")
        } catch {
            #expect(error == .wrongRevisionOrPatched(
                game: .x1,
                title: "MEGAMAN X",
                sha256: ROMCheck.sha256(of: rev0),
                crc32: expectedCRC32(rev0),
                reason: .otherRevision
            ))
        }

        // Wrong region (Rockman X Japan)
        let jp = makeSyntheticLoROM(title: "ROCKMAN X", country: 0, version: 0, fill: 0x11)
        do {
            _ = try ROMCheck.verify(data: jp, expectedGame: .x1, expectedHashes: hashes)
            Issue.record("Expected wrongRevisionOrPatched for JP region")
        } catch {
            #expect(error == .wrongRevisionOrPatched(
                game: .x1,
                title: "ROCKMAN X",
                sha256: ROMCheck.sha256(of: jp),
                crc32: expectedCRC32(jp),
                reason: .otherRegion
            ))
        }

        // Patched X1 (invalid checksum)
        let patched = makeSyntheticLoROM(title: "MEGAMAN X", country: 1, version: 1, fill: 0x77, validChecksum: false)
        do {
            _ = try ROMCheck.verify(data: patched, expectedGame: .x1, expectedHashes: hashes)
            Issue.record("Expected wrongRevisionOrPatched for patched ROM")
        } catch {
            #expect(error == .wrongRevisionOrPatched(
                game: .x1,
                title: "MEGAMAN X",
                sha256: ROMCheck.sha256(of: patched),
                crc32: expectedCRC32(patched),
                reason: .patched
            ))
        }

        // Other SNES game with LoROM title at 0x7FC0
        let other = makeSyntheticLoROM(title: "SUPER METROID", country: 1, version: 0, fill: 0x88)
        do {
            _ = try ROMCheck.verify(data: other, expectedGame: .x1, expectedHashes: hashes)
            Issue.record("Expected otherGame")
        } catch {
            #expect(error == .otherGame(
                title: "SUPER METROID",
                sha256: ROMCheck.sha256(of: other),
                crc32: expectedCRC32(other)
            ))
        }
    }

    @Test("Rejects non-ROMs, wrong sizes, and unsupported extensions")
    func nonROMAndSizeRejections() async throws {
        let invalidData = Data(repeating: 0, count: 256 * 1024)
        #expect(throws: ROMCheck.Problem.notROM) {
            try ROMCheck.verify(data: invalidData)
        }

        let badSize = Data(repeating: 0, count: 100_000)
        #expect(throws: ROMCheck.Problem.wrongSize) {
            try ROMCheck.verify(data: badSize)
        }

        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let txtURL = dir.appending(path: "notes.txt")
        try Data("not a rom".utf8).write(to: txtURL)
        do {
            _ = try await ROMCheck.verify(url: txtURL)
            Issue.record("Expected notROM for .txt")
        } catch {
            #expect(error == .notROM)
        }
    }

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "MMXLauncherPlusTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeSyntheticLoROM(
        title: String,
        country: UInt8,
        version: UInt8,
        fill: UInt8,
        validChecksum: Bool = true
    ) -> Data {
        var data = Data(repeating: fill, count: 256 * 1024)
        let padded = title.padding(toLength: 21, withPad: " ", startingAt: 0)
        for (index, byte) in padded.utf8.prefix(21).enumerated() {
            data[0x7FC0 + index] = byte
        }
        data[0x7FD9] = country
        data[0x7FDB] = version
        if validChecksum {
            data[0x7FDC] = 0x34
            data[0x7FDD] = 0x12
            data[0x7FDE] = 0xCB
            data[0x7FDF] = 0xED
        } else {
            data[0x7FDC] = 0x00
            data[0x7FDD] = 0x00
            data[0x7FDE] = 0x00
            data[0x7FDF] = 0x00
        }
        return data
    }

    private func expectedCRC32(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { raw in
            let ptr = raw.bindMemory(to: Bytef.self).baseAddress
            return UInt32(truncatingIfNeeded: zlib.crc32(0, ptr, uInt(raw.count)))
        }
    }
}
