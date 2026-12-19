import Cchdr
import Foundation

/// The first track of a CD's CHD, read as if it were its raw 2352-byte .bin. Takes what the ports take: a raw
/// MODE2 track with no pregap. Not safe from two threads at once.
final class CHDImage {
    static let magic = Data("MComprHD".utf8)
    /// A frame in a CHD: the sector, then 96 bytes of subcode.
    private static let frameSize = 2448
    private static let sectorSize = Int(DiscVolume.sectorSize)
    /// No CD is longer than 100 minutes; a damaged count must not fill the disk.
    private static let mostFrames = 450_000

    let frames: Int
    var size: UInt64 { UInt64(frames) * DiscVolume.sectorSize }

    private let file: OpaquePointer
    private let framesPerHunk: Int
    private var hunk: [UInt8]
    private var loaded: UInt32?

    init(_ url: URL) throws(ROMCheck.Problem) {
        var opened: OpaquePointer?
        guard chd_open(url.path, 1, nil, &opened) == CHDERR_NONE, let opened else { throw .unreadable }
        guard let header = chd_get_header(opened)?.pointee, let track = Self.firstTrack(opened),
              track["TRACK"] == "1", track["TYPE"] == "MODE2_RAW", Int(track["PREGAP"] ?? "0") == 0,
              header.unitbytes == UInt32(Self.frameSize), header.hunkbytes > 0, header.hunkbytes % header.unitbytes == 0
        else {
            chd_close(opened)
            throw .discNotRaw
        }
        guard let frames = track["FRAMES"].flatMap({ Int($0) }), (1...Self.mostFrames).contains(frames),
              UInt64(frames) * UInt64(Self.frameSize) <= header.logicalbytes
        else {
            chd_close(opened)
            throw .unreadable
        }
        file = opened
        self.frames = frames
        framesPerHunk = Int(header.hunkbytes) / Self.frameSize
        hunk = [UInt8](repeating: 0, count: Int(header.hunkbytes))
    }

    deinit { chd_close(file) }

    /// Bytes of the track, or nil past its end or when that part of the CHD is damaged (each hunk has a checksum).
    func read(_ offset: UInt64, _ count: Int) -> Data? {
        guard count >= 0, offset <= size, UInt64(count) <= size - offset else { return nil }
        var data = Data(capacity: count)
        var position = Int(offset)
        while data.count < count {
            let frame = position / Self.sectorSize, within = position % Self.sectorSize
            let number = UInt32(frame / framesPerHunk)
            if loaded != number {
                loaded = nil
                guard chd_read(file, number, &hunk) == CHDERR_NONE else { return nil }
                loaded = number
            }
            let start = frame % framesPerHunk * Self.frameSize + within
            let length = min(Self.sectorSize - within, count - data.count)
            data.append(contentsOf: hunk[start..<(start + length)])
            position += length
        }
        return data
    }

    /// "TRACK:1 TYPE:MODE2_RAW SUBTYPE:NONE FRAMES:300000 PREGAP:0 …" as a dictionary.
    private static func firstTrack(_ file: OpaquePointer) -> [String: String]? {
        for tag in ["CHT2", "CHTR"] {
            var text = [UInt8](repeating: 0, count: 256)
            let code = tag.utf8.reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
            guard chd_get_metadata(file, code, 0, &text, 255, nil, nil, nil) == CHDERR_NONE else { continue }
            let pairs = String(decoding: text.prefix { $0 != 0 }, as: UTF8.self).split(separator: " ").compactMap { part -> (String, String)? in
                let pair = part.split(separator: ":", maxSplits: 1).map(String.init)
                return pair.count == 2 ? (pair[0], pair[1]) : nil
            }
            return Dictionary(pairs, uniquingKeysWith: { first, _ in first })
        }
        return nil
    }
}
