import Foundation

/// Reads and updates `snesrecomp`'s preloaded mod state (`<gameDir>/mods/preloaded/state.toml`)
/// for `[[shared_resource]]` donor ROM entries without disturbing any other TOML sections, keys,
/// blank lines, or comments.
public enum ModState {
    /// Returns `<gameDir>/mods/preloaded/state.toml`.
    public static func file(in gameDir: URL) -> URL {
        gameDir
            .appending(path: "mods", directoryHint: .isDirectory)
            .appending(path: "preloaded", directoryHint: .isDirectory)
            .appending(path: "state.toml")
    }

    /// Reads all `[[shared_resource]]` entries (`id` -> `path`) from `url`.
    /// Returns an empty dictionary when the file does not exist or cannot be read.
    public static func sharedResources(in url: URL) -> [String: String] {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else {
            return [:]
        }
        return sharedResources(in: text)
    }

    /// Parses all `[[shared_resource]]` entries (`id` -> `path`) from TOML `text`.
    public static func sharedResources(in text: String) -> [String: String] {
        let parsed = parse(text)
        var result: [String: String] = [:]
        for block in parsed.blocks {
            if let key = block.key, let path = block.path {
                result[key] = path
            }
        }
        return result
    }

    /// Updates `[[shared_resource]]` entries in `url`:
    /// - A non-nil path updates the existing matching `[[shared_resource]]` block in place, or appends a new one.
    /// - A `nil` value removes any matching `[[shared_resource]]` block(s).
    /// All other TOML tables, arrays of tables, keys, blank lines, and comments are preserved verbatim.
    public static func setSharedResources(_ resources: [String: String?], in url: URL) throws {
        guard !resources.isEmpty else { return }

        let fm = FileManager.default
        if !fm.fileExists(atPath: url.path) {
            let nonNil = resources.compactMapValues { $0 }
            guard !nonNil.isEmpty else { return }
            let content = updatingSharedResources(resources, in: "")
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url, options: .atomic)
            return
        }

        let existing = try String(contentsOf: url, encoding: .utf8)
        let updated = updatingSharedResources(resources, in: existing)
        guard updated != existing else { return }
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(updated.utf8).write(to: url, options: .atomic)
    }

    /// Pure string transformation applying `resources` updates to TOML `text`.
    public static func updatingSharedResources(_ resources: [String: String?], in text: String) -> String {
        guard !resources.isEmpty else { return text }

        let parsed = parse(text)
        let lines = parsed.lines
        let lineEnding = parsed.lineEnding

        var handledKeys = Set<String>()
        var removedIndices = Set<Int>()
        var replacements: [Int: String] = [:]
        var insertionsAfter: [Int: [String]] = [:]

        func markBlockRemoved(_ block: SharedResourceBlock) {
            let lastContent = block.lastContentLine
            for idx in block.startLine...lastContent {
                removedIndices.insert(idx)
            }

            let hasLineAfter = lastContent + 1 < block.endLine
            let nextIsBlank = hasLineAfter && lines[lastContent + 1].trimmingCharacters(in: .whitespaces).isEmpty
            let prevVisibleIndex = (0..<block.startLine).reversed().first { !removedIndices.contains($0) }
            let prevIsBlankOrStart = prevVisibleIndex.map { lines[$0].trimmingCharacters(in: .whitespaces).isEmpty } ?? true

            if nextIsBlank && prevIsBlankOrStart {
                removedIndices.insert(lastContent + 1)
            } else if block.endLine == lines.count,
                      let prev = prevVisibleIndex,
                      lines[prev].trimmingCharacters(in: .whitespaces).isEmpty {
                removedIndices.insert(prev)
            }
        }

        for block in parsed.blocks {
            guard let key = block.key, let change = resources[key] else {
                continue
            }

            switch change {
            case .none:
                markBlockRemoved(block)

            case .some(let newPath):
                if handledKeys.contains(key) {
                    markBlockRemoved(block)
                    continue
                }
                handledKeys.insert(key)
                let escapedPath = escapeTOMLString(newPath)
                if block.usesOldKeyName, let keyLine = block.keyLine {
                    replacements[keyLine] = "\(block.keyIndent)id = \"\(escapeTOMLString(key))\""
                }
                if let pathLine = block.pathLine {
                    replacements[pathLine] = "\(block.pathIndent)path = \"\(escapedPath)\"\(block.pathTrailing)"
                } else {
                    let anchor = block.keyLine ?? block.startLine
                    insertionsAfter[anchor, default: []].append("\(block.keyIndent)path = \"\(escapedPath)\"")
                }
            }
        }

        var resultLines: [String] = []
        resultLines.reserveCapacity(lines.count + resources.count * 4)
        for index in lines.indices where !removedIndices.contains(index) {
            resultLines.append(replacements[index] ?? lines[index])
            if let extra = insertionsAfter[index] {
                resultLines.append(contentsOf: extra)
            }
        }

        let additions = resources
            .compactMap { key, value -> (String, String)? in
                guard let value, !handledKeys.contains(key) else { return nil }
                return (key, value)
            }
            .sorted { $0.0 < $1.0 }

        if !additions.isEmpty {
            // Trim trailing blank lines only when appending so separator spacing stays uniform.
            while let last = resultLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                resultLines.removeLast()
            }
            for (key, path) in additions {
                if !resultLines.isEmpty {
                    resultLines.append("")
                }
                resultLines.append("[[shared_resource]]")
                resultLines.append("id = \"\(escapeTOMLString(key))\"")
                resultLines.append("path = \"\(escapeTOMLString(path))\"")
            }
        }

        if resultLines.isEmpty {
            return ""
        }
        let body = resultLines.joined(separator: lineEnding)
        let needsTrailing = parsed.hadTrailingNewline || !additions.isEmpty
        return needsTrailing ? body + lineEnding : body
    }

    // MARK: - TOML String Escaping & Parsing

    static func escapeTOMLString(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out.append("\\\\")
            case "\"": out.append("\\\"")
            case "\u{08}": out.append("\\b")
            case "\u{0C}": out.append("\\f")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    out.append(String(format: "\\u%04X", scalar.value))
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    private struct ParsedFile {
        var lines: [String]
        var lineEnding: String
        var hadTrailingNewline: Bool
        var blocks: [SharedResourceBlock]
    }

    private struct SharedResourceBlock {
        var startLine: Int
        var endLine: Int
        var key: String?
        var keyLine: Int?
        /// Launchers up to 0.4.0 wrote `key`, which the game never read.
        var usesOldKeyName = false
        var keyIndent: String = ""
        var path: String?
        var pathLine: Int?
        var pathIndent: String = ""
        var pathTrailing: String = ""
        var lastContentLine: Int
    }

    private static func parse(_ text: String) -> ParsedFile {
        let lineEnding = text.contains("\r\n") ? "\r\n" : "\n"
        let hadTrailingNewline = text.hasSuffix("\n") || text.hasSuffix("\r\n")

        var lines: [String]
        if text.isEmpty {
            lines = []
        } else {
            lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { sub in
                sub.hasSuffix("\r") ? String(sub.dropLast()) : String(sub)
            }
            if hadTrailingNewline, lines.last == "" {
                lines.removeLast()
            }
        }

        var blocks: [SharedResourceBlock] = []
        var activeBlock: SharedResourceBlock?
        var bracketDepth = 0

        for index in lines.indices {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if bracketDepth == 0, let isSharedResource = parseHeaderKind(trimmedLine: trimmed) {
                if var finished = activeBlock {
                    finished.endLine = index
                    blocks.append(finished)
                }
                if isSharedResource {
                    activeBlock = SharedResourceBlock(
                        startLine: index,
                        endLine: lines.count,
                        lastContentLine: index
                    )
                } else {
                    activeBlock = nil
                }
                continue
            }

            if var block = activeBlock, !trimmed.isEmpty, !trimmed.hasPrefix("#") {
                if let assignment = parseKeyValueAssignment(line) {
                    if assignment.key == "id" || assignment.key == "key", let parsed = parseTOMLString(assignment.rawValue) {
                        block.key = parsed.value
                        block.keyLine = index
                        block.usesOldKeyName = assignment.key == "key"
                        block.keyIndent = assignment.indent
                    } else if assignment.key == "path", let parsed = parseTOMLString(assignment.rawValue) {
                        block.path = parsed.value
                        block.pathLine = index
                        block.pathIndent = assignment.indent
                        block.pathTrailing = parsed.trailing
                    }
                    block.lastContentLine = index
                    activeBlock = block
                } else {
                    block.lastContentLine = index
                    activeBlock = block
                }
            }

            bracketDepth = max(0, bracketDepth + bracketDelta(in: line))
        }

        if var finished = activeBlock {
            finished.endLine = lines.count
            blocks.append(finished)
        }

        return ParsedFile(
            lines: lines,
            lineEnding: lineEnding,
            hadTrailingNewline: hadTrailingNewline,
            blocks: blocks
        )
    }

    private static func parseHeaderKind(trimmedLine: String) -> (Bool)? {
        // Returns true for [[shared_resource]], false for any other [table] / [[array]], nil if not a header.
        guard trimmedLine.hasPrefix("[") else { return nil }
        if trimmedLine.hasPrefix("[[") {
            let afterOpen = trimmedLine.dropFirst(2)
            guard let closeRange = afterOpen.range(of: "]]") else { return nil }
            let remainder = afterOpen[closeRange.upperBound...].trimmingCharacters(in: .whitespaces)
            guard remainder.isEmpty || remainder.hasPrefix("#") else { return nil }
            let name = afterOpen[..<closeRange.lowerBound].trimmingCharacters(in: .whitespaces)
            return name == "shared_resource"
        } else {
            let afterOpen = trimmedLine.dropFirst(1)
            guard let closeIndex = afterOpen.firstIndex(of: "]") else { return nil }
            let remainder = afterOpen[afterOpen.index(after: closeIndex)...].trimmingCharacters(in: .whitespaces)
            guard remainder.isEmpty || remainder.hasPrefix("#") else { return nil }
            return false
        }
    }

    private struct Assignment {
        var indent: String
        var key: String
        var rawValue: String
    }

    private static func parseKeyValueAssignment(_ line: String) -> Assignment? {
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let content = line.dropFirst(indent.count)
        guard !content.isEmpty, !content.hasPrefix("#") else { return nil }
        guard let eqIndex = content.firstIndex(of: "=") else { return nil }

        let rawKey = content[..<eqIndex].trimmingCharacters(in: .whitespaces)
        let key: String
        if rawKey.hasPrefix("\""), rawKey.hasSuffix("\""), rawKey.count >= 2 {
            key = String(rawKey.dropFirst().dropLast())
        } else if rawKey.hasPrefix("'"), rawKey.hasSuffix("'"), rawKey.count >= 2 {
            key = String(rawKey.dropFirst().dropLast())
        } else {
            key = rawKey
        }
        guard !key.isEmpty else { return nil }

        let rawValue = String(content[content.index(after: eqIndex)...])
        return Assignment(indent: indent, key: key, rawValue: rawValue)
    }

    private static func parseTOMLString(_ raw: String) -> (value: String, trailing: String)? {
        let trimmed = raw.drop(while: { $0 == " " || $0 == "\t" })
        guard let quote = trimmed.first, quote == "\"" || quote == "'" else {
            return nil
        }

        // Ignore multiline strings (""" or '''), which are not expected for single-line keys/paths.
        if trimmed.hasPrefix("\"\"\"") || trimmed.hasPrefix("'''") {
            return nil
        }

        var index = trimmed.index(after: trimmed.startIndex)
        var out = ""

        if quote == "'" {
            while index < trimmed.endIndex {
                let ch = trimmed[index]
                if ch == "'" {
                    let after = String(trimmed[trimmed.index(after: index)...])
                    let afterTrimmed = after.trimmingCharacters(in: .whitespaces)
                    guard afterTrimmed.isEmpty || afterTrimmed.hasPrefix("#") else { return nil }
                    return (out, after)
                }
                out.append(ch)
                index = trimmed.index(after: index)
            }
            return nil
        }

        while index < trimmed.endIndex {
            let ch = trimmed[index]
            if ch == "\"" {
                let after = String(trimmed[trimmed.index(after: index)...])
                let afterTrimmed = after.trimmingCharacters(in: .whitespaces)
                guard afterTrimmed.isEmpty || afterTrimmed.hasPrefix("#") else { return nil }
                return (out, after)
            }
            if ch == "\\" {
                let nextIndex = trimmed.index(after: index)
                guard nextIndex < trimmed.endIndex else { return nil }
                let esc = trimmed[nextIndex]
                switch esc {
                case "\\": out.append("\\")
                case "\"": out.append("\"")
                case "b": out.append("\u{08}")
                case "f": out.append("\u{0C}")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "u", "U":
                    let hexLen = esc == "u" ? 4 : 8
                    let hexStart = trimmed.index(after: nextIndex)
                    guard let hexEnd = trimmed.index(hexStart, offsetBy: hexLen, limitedBy: trimmed.endIndex),
                          let code = UInt32(trimmed[hexStart..<hexEnd], radix: 16),
                          let scalar = UnicodeScalar(code)
                    else { return nil }
                    out.unicodeScalars.append(scalar)
                    index = hexEnd
                    continue
                default:
                    return nil
                }
                index = trimmed.index(after: nextIndex)
                continue
            }
            out.append(ch)
            index = trimmed.index(after: index)
        }
        return nil
    }

    private static func bracketDelta(in line: String) -> Int {
        var delta = 0
        var inBasic = false
        var inLiteral = false
        var escaped = false

        for ch in line {
            if inBasic {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inBasic = false
                }
                continue
            }
            if inLiteral {
                if ch == "'" {
                    inLiteral = false
                }
                continue
            }
            if ch == "#" { break }
            switch ch {
            case "\"": inBasic = true
            case "'": inLiteral = true
            case "[": delta += 1
            case "]": delta -= 1
            default: break
            }
        }
        return delta
    }
}
