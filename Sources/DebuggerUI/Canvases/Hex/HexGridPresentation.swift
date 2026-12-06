import Foundation
import DebuggerCore

/// Complete input for the hex dump canvas.
public struct HexGridModel: Equatable, Sendable {
    /// Memory to display; nil shows "No memory loaded".
    public let chunk: MemoryChunk?
    /// Byte offsets (from `chunk.address`) that changed since the previous stop.
    public let changedOffsets: Set<Int>
    /// Hex digits in the row address column.
    public let addressWidth: Int
    /// Start offsets of search matches, ascending; each `searchLength` bytes long.
    public let searchMatches: [Int]
    public let searchLength: Int
    /// Start offset of the match being shown; the canvas scrolls to it when it changes.
    public let currentMatchOffset: Int?

    public static let empty = HexGridModel(chunk: nil, changedOffsets: [], addressWidth: 16)

    public init(chunk: MemoryChunk?, changedOffsets: Set<Int> = [], addressWidth: Int = 16,
                searchMatches: [Int] = [], searchLength: Int = 0, currentMatchOffset: Int? = nil) {
        self.chunk = chunk
        self.changedOffsets = changedOffsets
        self.addressWidth = addressWidth
        self.searchMatches = searchMatches
        self.searchLength = searchLength
        self.currentMatchOffset = currentMatchOffset
    }

    public static func make(chunk: MemoryChunk?, changedOffsets: Set<Int>, architecture: TargetArchitecture,
                            searchMatches: [Int] = [], searchLength: Int = 0, currentMatchOffset: Int? = nil) -> HexGridModel {
        HexGridModel(chunk: chunk, changedOffsets: changedOffsets, addressWidth: architecture.hexAddressWidth,
                     searchMatches: searchMatches, searchLength: searchLength, currentMatchOffset: currentMatchOffset)
    }

    /// How a byte takes part in the search.
    public enum SearchHighlight: Equatable, Sendable {
        case none
        case match
        /// Inside the match being shown.
        case current
    }

    public func searchHighlight(at offset: Int) -> SearchHighlight {
        guard HexSearch.matchIndex(covering: offset, matches: searchMatches, length: searchLength) != nil else {
            return .none
        }
        if let current = currentMatchOffset, offset >= current, offset < current + searchLength { return .current }
        return .match
    }

    /// Row holding the current match, to scroll to.
    public var currentMatchRow: Int? {
        currentMatchOffset.map { $0 / HexGridLayout.bytesPerRow }
    }
}

/// User intents emitted by the hex dump canvas.
public enum HexGridAction: Hashable, Sendable {
    /// Send up to 8 bytes at a clicked offset to the value inspector, labelled with their address.
    case inspect(bytes: Data, label: String)
}

// MARK: - Pure helpers used by HexNSView

/// Geometry of the 16-bytes-per-row grid. All x positions are in canvas coordinates.
struct HexGridLayout {
    static let bytesPerRow = 16
    static let rowHeight: CGFloat = 19.0
    static let minContentWidth: CGFloat = 720

    let addressWidth: Int

    /// X where the first hex byte starts, after the address column.
    var hexStartX: CGFloat { CGFloat(addressWidth + 4) * 7.5 + 12 }

    /// X of the hex byte in column `col` (0…15); an extra gap separates the two 8-byte halves.
    func byteX(col: Int) -> CGFloat {
        let gap: CGFloat = col >= 8 ? 10 : 0
        return hexStartX + CGFloat(col) * 24.0 + gap
    }

    var asciiStartX: CGFloat { byteX(col: 15) + 34 }

    func asciiX(col: Int) -> CGFloat { asciiStartX + CGFloat(col) * 8.2 }

    static func rowCount(byteCount: Int) -> Int {
        (byteCount + bytesPerRow - 1) / bytesPerRow
    }

    /// Hex column under `x`. Clicks outside any byte (address or ASCII area) pick column 0.
    func column(atX x: CGFloat) -> Int {
        for col in 0..<Self.bytesPerRow {
            let bx = byteX(col: col)
            if x >= bx - 2 && x <= bx + 22 {
                return col
            }
        }
        return 0
    }

    /// Byte offset under a point, or nil when outside the loaded bytes.
    func offset(atX x: CGFloat, y: CGFloat, byteCount: Int) -> Int? {
        let row = Int(y / Self.rowHeight)
        guard row >= 0 else { return nil }
        let offset = row * Self.bytesPerRow + column(atX: x)
        return (offset >= 0 && offset < byteCount) ? offset : nil
    }
}

/// The 8-byte window selected by clicking a byte.
enum HexGridSelection {
    static let length = 8

    static func contains(_ offset: Int, selectedOffset: Int?) -> Bool {
        selectedOffset.map { offset >= $0 && offset < $0 + length } ?? false
    }

    /// Bytes and address label sent to the value inspector for a click at `offset`.
    static func inspection(of chunk: MemoryChunk, at offset: Int) -> (bytes: Data, label: String)? {
        guard offset >= 0, offset < chunk.bytes.count else { return nil }
        let len = min(length, chunk.bytes.count - offset)
        let start = chunk.bytes.startIndex + offset
        return (Data(chunk.bytes[start..<(start + len)]), chunk.address.adding(Int64(offset)).shortHex)
    }
}

/// Text for one byte in the hex and ASCII columns.
enum HexByteCell {
    static func hex(_ byte: UInt8) -> String { String(format: "%02x", byte) }

    static func isPrintable(_ byte: UInt8) -> Bool { byte >= 32 && byte < 127 }

    static func ascii(_ byte: UInt8) -> String {
        isPrintable(byte) ? String(UnicodeScalar(byte)) : "."
    }
}
