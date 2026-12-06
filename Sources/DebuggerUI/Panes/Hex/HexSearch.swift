import Foundation
import DebuggerCore

/// How the hex search field is read.
public enum HexSearchMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    /// UTF-8 text, e.g. `Linux version`.
    case text = "Text"
    /// Byte values, e.g. `7f 45 4c 46` or `0x7f,0x45`.
    case hex = "Hex"

    public var id: String { rawValue }
}

/// What the hex search field holds.
public struct HexSearchQuery: Hashable, Sendable {
    public var text: String
    public var mode: HexSearchMode
    /// Text mode only: whether letter case must match.
    public var caseSensitive: Bool

    public init(text: String = "", mode: HexSearchMode = .text, caseSensitive: Bool = false) {
        self.text = text
        self.mode = mode
        self.caseSensitive = caseSensitive
    }

    public var isEmpty: Bool { text.isEmpty }

    /// Bytes to look for; nil when empty or not valid hex.
    public var pattern: [UInt8]? {
        guard !text.isEmpty else { return nil }
        switch mode {
        case .text: return Array(text.utf8)
        case .hex: return HexBytesParser.parse(text).map(Array.init)
        }
    }

    /// Whether letters are compared without case: text mode without "match case".
    var ignoresCase: Bool { mode == .text && !caseSensitive }
}

/// Byte-pattern search over the loaded hex chunk.
public enum HexSearch {
    /// Matches beyond this are not collected (the status says "10000+").
    public static let maxMatches = 10_000

    /// Start offsets of every occurrence of `pattern` in `chunk`, overlapping ones included, ascending.
    /// Occurrences touching unreadable bytes are skipped.
    public static func matches(of pattern: [UInt8], in chunk: MemoryChunk, ignoringCase: Bool) -> [Int] {
        let bytes = [UInt8](chunk.bytes)
        guard !pattern.isEmpty, pattern.count <= bytes.count else { return [] }
        let needle = ignoringCase ? pattern.map(lowercased) : pattern
        let unreadable = chunk.unreadableOffsets

        var found: [Int] = []
        let lastStart = bytes.count - needle.count
        var start = 0
        while start <= lastStart {
            var i = 0
            while i < needle.count {
                let b = ignoringCase ? lowercased(bytes[start + i]) : bytes[start + i]
                if b != needle[i] || unreadable.contains(start + i) { break }
                i += 1
            }
            if i == needle.count {
                found.append(start)
                if found.count >= maxMatches { break }
            }
            start += 1
        }
        return found
    }

    /// Index in `matches` (ascending starts, all `length` long) of a match covering `offset`, or nil.
    /// With equal lengths, the last start at or before `offset` reaches furthest, so it alone decides.
    public static func matchIndex(covering offset: Int, matches: [Int], length: Int) -> Int? {
        guard length > 0, !matches.isEmpty else { return nil }
        var lo = 0
        var hi = matches.count - 1
        var candidate: Int?
        while lo <= hi {
            let mid = (lo + hi) / 2
            if matches[mid] <= offset {
                candidate = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        guard let candidate, offset < matches[candidate] + length else { return nil }
        return candidate
    }

    /// "3 of 12", "No matches", "Invalid hex bytes"…; nil when nothing is typed.
    public static func statusText(query: HexSearchQuery, matchCount: Int, currentIndex: Int?, hasMemory: Bool) -> String? {
        guard !query.isEmpty else { return nil }
        guard query.pattern != nil else { return "Invalid hex bytes" }
        guard hasMemory else { return "No memory loaded" }
        guard matchCount > 0 else { return "No matches" }
        let total = matchCount >= maxMatches ? "\(maxMatches)+" : "\(matchCount)"
        guard let currentIndex else { return "\(total) matches" }
        return "\(currentIndex + 1) of \(total)"
    }

    private static func lowercased(_ byte: UInt8) -> UInt8 {
        (byte >= 0x41 && byte <= 0x5a) ? byte + 0x20 : byte
    }
}
