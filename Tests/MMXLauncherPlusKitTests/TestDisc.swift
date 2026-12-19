import Foundation
@testable import MMXLauncherPlusKit

/// A folder of its own for one test, removed with it.
final class TestFolder {
    let url = FileManager.default.temporaryDirectory.appending(path: "MMXLauncherPlusTests-\(UUID().uuidString)", directoryHint: .isDirectory)
    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    @discardableResult
    func write(_ text: String, to name: String) throws -> URL {
        let file = url.appending(path: name)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        return file
    }
}

/// Makes a tiny ISO 9660 image with the files a disc is recognized by. No game data.
enum TestDisc {
    static let x4 = ["SYSTEM.CNF": "BOOT = cdrom:\\SLUS_005.61;1\r\nTCB = 4\r\n", "SLUS_005.61": "PS-X EXE and its code"]
    static let x5 = ["SYSTEM.CNF": "BOOT=cdrom:SLUS_013.34;1", "SLUS_013.34": "PS-X EXE"]
    static let other = ["SYSTEM.CNF": "BOOT = cdrom:\\SLES_025.58;1", "SLES_025.58": "PS-X EXE"]

    static func sectors(_ files: [String: String]) -> [Data] {
        var sectors = [Data](repeating: Data(count: 2048), count: 24)
        var next = 24
        func add(_ content: Data) -> (UInt32, UInt32) {
            sectors.append(content + Data(count: 2048 - content.count))
            next += 1
            return (UInt32(next - 1), UInt32(content.count))
        }
        func record(_ name: [UInt8], _ sector: UInt32, _ size: UInt32, folder: Bool) -> Data {
            var data = Data(count: 33) + Data(name)
            if data.count % 2 == 1 { data.append(0) }
            data[0] = UInt8(data.count)
            for i in 0..<4 {
                data[2 + i] = UInt8(truncatingIfNeeded: sector >> (8 * UInt32(i)))
                data[10 + i] = UInt8(truncatingIfNeeded: size >> (8 * UInt32(i)))
            }
            data[25] = folder ? 2 : 0
            data[32] = UInt8(name.count)
            return data
        }
        var root = record([0], 18, 2048, folder: true) + record([1], 18, 2048, folder: true)
        for folder in Set(files.keys.filter { $0.contains("/") }.map { String($0.split(separator: "/")[0]) }) {
            var listing = Data()
            for (path, text) in files where path.hasPrefix(folder + "/") {
                let (sector, size) = add(Data(text.utf8))
                listing += record(Array((path.split(separator: "/")[1] + ";1").utf8), sector, size, folder: false)
            }
            let (sector, _) = add(listing)
            root += record(Array(folder.utf8), sector, 2048, folder: true)
        }
        for (path, text) in files where !path.contains("/") {
            let (sector, size) = add(Data(text.utf8))
            root += record(Array((path + ";1").utf8), sector, size, folder: false)
        }
        sectors[18] = root + Data(count: 2048 - root.count)
        var descriptor = Data([1]) + Data("CD001".utf8) + Data([1]) + Data(count: 2041)
        descriptor.replaceSubrange(156..<190, with: record([0], 18, 2048, folder: true))
        sectors[16] = descriptor
        return sectors
    }

    static func raw(_ files: [String: String]) -> Data {
        sectors(files).reduce(into: Data()) { $0 += Data(count: 24) + $1 + Data(count: 280) }
    }

    static func iso(_ files: [String: String]) -> Data {
        sectors(files).reduce(into: Data()) { $0 += $1 }
    }

    /// An uncompressed CHD version 5 around raw sectors, laid out as chdman does.
    static func chd(_ raw: Data, type: String = "MODE2_RAW", pregap: Int = 0, frames: Int? = nil) -> Data {
        let frameCount = raw.count / 2352, hunks = (frameCount + 7) / 8, hunkBytes = 8 * 2448
        func big(_ value: Int, _ count: Int) -> Data { Data((0..<count).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) }) }
        let text = Data("TRACK:1 TYPE:\(type) SUBTYPE:NONE FRAMES:\(frames ?? frameCount) PREGAP:\(pregap) PGTYPE:MODE1 PGSUB:RW POSTGAP:0\0".utf8)
        let metadata = 124 + hunks * 4
        var data = CHDImage.magic + big(124, 4) + big(5, 4) + Data(count: 16)
        data += big(hunks * hunkBytes, 8) + big(124, 8) + big(metadata, 8) + big(hunkBytes, 4) + big(2448, 4) + Data(count: 60)
        for hunk in 0..<hunks { data += big(hunk + 1, 4) }
        data += Data("CHT2".utf8) + big(1, 1) + big(text.count, 3) + big(0, 8) + text
        data += Data(count: hunkBytes - data.count)
        for frame in 0..<(hunks * 8) {
            data += frame < frameCount ? raw[(frame * 2352)..<((frame + 1) * 2352)] + Data(count: 96) : Data(count: 2448)
        }
        return data
    }

    static func cue(bin: String, index: String = "00:00:00") -> String {
        "FILE \"\(bin)\" BINARY\r\n  TRACK 01 MODE2/2352\r\n    INDEX 01 \(index)\r\n"
    }
}
