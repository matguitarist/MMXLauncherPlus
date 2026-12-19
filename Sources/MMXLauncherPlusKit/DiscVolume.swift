import Foundation

/// The parts of a .cue file that matter: the first track's .bin and where its data starts.
struct CueSheet {
    var image: URL
    var offset: UInt64

    init(_ url: URL) throws(ROMCheck.Problem) {
        guard let data = try? Data(contentsOf: url), data.count < 65_536 else { throw .unreadable }
        // Latin-1 reads any byte, for a name an old tool wrote in another encoding.
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        var name: String?
        var isData = false
        var start: UInt64?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "\u{FEFF}")))
            let upper = line.uppercased()
            if upper.hasPrefix("FILE "), name == nil {
                let rest = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                if rest.hasPrefix("\"") {
                    name = rest.dropFirst().prefix { $0 != "\"" }.description
                } else {
                    name = rest.prefix { !$0.isWhitespace }.description
                }
            } else if upper.hasPrefix("TRACK ") {
                if start != nil { break }
                isData = upper.contains("MODE2/2352")
            } else if upper.hasPrefix("INDEX 01"), start == nil {
                let parts = upper.dropFirst(8).trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { UInt64($0) }
                guard parts.count == 3, parts[0] < 100, parts[1] < 60, parts[2] < 75 else { throw .badCue }
                start = ((parts[0] * 60 + parts[1]) * 75 + parts[2]) * DiscVolume.sectorSize
            }
        }
        guard let name, !name.isEmpty, isData, let start else { throw .badCue }
        image = name.hasPrefix("/") ? URL(fileURLWithPath: name) : url.deletingLastPathComponent().appending(path: name)
        offset = start
    }
}

/// Read-only access to the ISO 9660 files of a MODE2/2352 or 2048-byte image. Every size and position comes from the image, so
/// each is checked before it's used.
final class DiscVolume {
    static let sectorSize: UInt64 = 2352
    private static let userSize = 2048

    let isRaw: Bool
    /// The bytes from one sector to the next, and where the data starts in each.
    private let stride: UInt64
    private let dataOffset: UInt64

    struct Entry: Equatable {
        var sector: UInt32
        var size: UInt32
        var isDirectory: Bool
    }

    /// Bytes of the image, nil past its end. A FileHandle closes with the closure that holds it.
    private let bytes: (UInt64, Int) -> Data?
    private let offset: UInt64
    /// Bytes of the track, from its first sector to the end of the image.
    let size: UInt64
    private var root = Entry(sector: 0, size: 0, isDirectory: true)

    convenience init(_ image: URL, offset: UInt64) throws(ROMCheck.Problem) {
        guard let handle = try? FileHandle(forReadingFrom: image) else { throw .unreadable }
        let length = (try? handle.seekToEnd()) ?? 0
        guard length > offset else { throw .unreadable }
        try self.init(offset: offset, size: length - offset) { position, count in
            guard (try? handle.seek(toOffset: position)) != nil else { return nil }
            return try? handle.read(upToCount: count)
        }
    }

    convenience init(chd: CHDImage) throws(ROMCheck.Problem) {
        try self.init(offset: 0, size: chd.size) { chd.read($0, $1) }
    }

    private init(offset: UInt64, size: UInt64, bytes: @escaping (UInt64, Int) -> Data?) throws(ROMCheck.Problem) {
        self.bytes = bytes
        self.offset = offset
        self.size = size
        func hasVolume(at position: UInt64) -> Bool {
            bytes(position, 6) == Data([1]) + Data("CD001".utf8)
        }
        isRaw = hasVolume(at: offset + 16 * Self.sectorSize + 24)
        guard isRaw || hasVolume(at: 16 * 2048) else { throw .notDisc }
        stride = isRaw ? Self.sectorSize : 2048
        dataOffset = isRaw ? 24 : 0
        guard let descriptor = sector(16) else { throw .notDisc }
        guard let (_, root, _) = Self.record(in: descriptor, at: 156), root.isDirectory else { throw .notDisc }
        self.root = root
    }

    func raw(_ position: UInt64, _ count: Int) -> Data? { bytes(offset + position, count) }

    /// The program the disc starts, from SYSTEM.CNF ("BOOT = cdrom:\\SLUS_005.61;1"), in capitals.
    var bootFile: String? {
        guard let entry = file("SYSTEM.CNF"), let data = read(entry, limit: 2048) else { return nil }
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0].uppercased() == "BOOT" else { continue }
            let name = parts[1].split(whereSeparator: { "\\:/".contains($0) }).last?.split(separator: ";").first
            return name.map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
        }
        return nil
    }

    /// The file at "FOLDER/NAME.EXT", compared without case and without the ";1" version.
    func file(_ path: String) -> Entry? {
        var current = root
        for part in path.split(separator: "/") {
            guard current.isDirectory, let next = child(String(part), of: current) else { return nil }
            current = next
        }
        return current.isDirectory ? nil : current
    }

    func read(_ entry: Entry, limit: Int) -> Data? {
        var data = Data()
        let size = min(Int(entry.size), limit)
        var number = entry.sector
        while data.count < size {
            guard let next = sector(number) else { return nil }
            data.append(next.prefix(size - data.count))
            number += 1
        }
        return data
    }

    private func sector(_ number: UInt32) -> Data? {
        guard let data = bytes(offset + UInt64(number) * stride + dataOffset, Self.userSize), data.count == Self.userSize else { return nil }
        return data
    }

    private func child(_ name: String, of folder: Entry) -> Entry? {
        // A folder of these games is a few sectors; a damaged size must not walk the whole disc.
        let sectors = min((folder.size + 2047) / 2048, 64)
        for index in 0..<sectors {
            guard let data = sector(folder.sector &+ index) else { return nil }
            var position = 0
            while let (found, entry, length) = Self.record(in: data, at: position) {
                if found.caseInsensitiveCompare(name) == .orderedSame { return entry }
                position += length
            }
        }
        return nil
    }

    /// One directory record: its name without the version, where the file is, and the record's length.
    private static func record(in data: Data, at position: Int) -> (String, Entry, Int)? {
        guard position + 33 < data.count else { return nil }
        let length = Int(data[position])
        let nameLength = Int(data[position + 32])
        guard length >= 34, position + length <= data.count, nameLength > 0, 33 + nameLength <= length else { return nil }
        func little(_ at: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(data[position + at + $1]) << (8 * UInt32($1)) }
        }
        let name = String(decoding: data[(position + 33)..<(position + 33 + nameLength)], as: UTF8.self)
        let entry = Entry(sector: little(2), size: little(10), isDirectory: data[position + 25] & 2 != 0)
        return (name.split(separator: ";").first.map(String.init) ?? name, entry, length)
    }
}
