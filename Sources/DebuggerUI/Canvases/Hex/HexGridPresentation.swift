import Foundation
import DebuggerCore

/// Everything the hex dump canvas renders, already decided. The view never sees the memory
/// chunk, changed offsets, search matches or the selection rules: it asks for rows by index
/// (only visible rows are built, so large reads stay cheap) and reports clicked offsets.
public struct HexGridViewModel: Hashable, Sendable {
    /// Hex digits in the row address column.
    public let addressWidth: Int
    public let byteCount: Int
    /// The search match to bring on screen; changes identity when another match is chosen.
    public let revealTarget: HexRevealTarget?

    private let chunk: MemoryChunk?
    private let changedOffsets: Set<Int>
    private let searchMatches: [Int]
    private let searchLength: Int
    private let currentMatchOffset: Int?
    private let selectedOffset: Int?

    public init(chunk: MemoryChunk?, changedOffsets: Set<Int> = [], addressWidth: Int = 16,
                searchMatches: [Int] = [], searchLength: Int = 0, currentMatchOffset: Int? = nil,
                selectedOffset: Int? = nil) {
        self.chunk = chunk
        self.changedOffsets = changedOffsets
        self.addressWidth = addressWidth
        self.searchMatches = searchMatches
        self.searchLength = searchLength
        self.currentMatchOffset = currentMatchOffset
        self.selectedOffset = selectedOffset
        self.byteCount = chunk?.bytes.count ?? 0
        self.revealTarget = currentMatchOffset.map {
            HexRevealTarget(matchOffset: $0,
                            firstRow: $0 / HexGridLayout.bytesPerRow,
                            lastRow: ($0 + max(1, searchLength) - 1) / HexGridLayout.bytesPerRow)
        }
    }

    public static let empty = HexGridViewModel(chunk: nil)

    public static func make(chunk: MemoryChunk?, changedOffsets: Set<Int>, architecture: TargetArchitecture,
                            searchMatches: [Int] = [], searchLength: Int = 0, currentMatchOffset: Int? = nil,
                            selectedOffset: Int? = nil) -> HexGridViewModel {
        HexGridViewModel(chunk: chunk, changedOffsets: changedOffsets, addressWidth: architecture.hexAddressWidth,
                         searchMatches: searchMatches, searchLength: searchLength,
                         currentMatchOffset: currentMatchOffset, selectedOffset: selectedOffset)
    }

    public var rowCount: Int { HexGridLayout.rowCount(byteCount: byteCount) }

    /// Shown instead of rows when nothing is loaded.
    public var emptyText: String? { byteCount == 0 ? "No memory loaded" : nil }

    /// The 0-based row: its address and up to 16 bytes.
    public func row(at row: Int) -> HexRowViewModel {
        guard let chunk, row >= 0, row < rowCount else { return HexRowViewModel(addressText: "", bytes: []) }
        let first = row * HexGridLayout.bytesPerRow
        let last = min(first + HexGridLayout.bytesPerRow, byteCount)
        let bytes = (first..<last).map { offset -> HexByteViewModel in
            let unreadable = chunk.unreadableOffsets.contains(offset)
            let byte = chunk.bytes[chunk.bytes.startIndex + offset]
            return HexByteViewModel(
                hex: unreadable ? "??" : HexByteCell.hex(byte),
                ascii: unreadable ? "" : HexByteCell.ascii(byte),
                isUnreadable: unreadable,
                isZero: !unreadable && byte == 0,
                isPrintable: !unreadable && HexByteCell.isPrintable(byte),
                isChanged: changedOffsets.contains(offset),
                isSelected: HexGridSelection.contains(offset, selectedOffset: selectedOffset),
                search: searchHighlight(at: offset)
            )
        }
        return HexRowViewModel(
            addressText: chunk.address.adding(Int64(first)).formattedHex(width: addressWidth, prefix: true),
            bytes: bytes)
    }

    /// How a byte takes part in the search.
    public enum SearchHighlight: Hashable, Sendable {
        case none
        case match
        /// Inside the match being shown.
        case current
    }

    func searchHighlight(at offset: Int) -> SearchHighlight {
        guard HexSearch.matchIndex(covering: offset, matches: searchMatches, length: searchLength) != nil else {
            return .none
        }
        if let current = currentMatchOffset, offset >= current, offset < current + searchLength { return .current }
        return .match
    }
}

public struct HexRowViewModel: Equatable, Sendable {
    public let addressText: String
    public let bytes: [HexByteViewModel]
}

/// One byte: its text in the hex and ASCII columns and how it is marked.
public struct HexByteViewModel: Equatable, Sendable {
    /// "0a", or "??" when unreadable.
    public let hex: String
    /// The printable character or ".", empty when unreadable.
    public let ascii: String
    public let isUnreadable: Bool
    public let isZero: Bool
    public let isPrintable: Bool
    /// Changed since the previous stop.
    public let isChanged: Bool
    /// Inside the clicked 8-byte selection.
    public let isSelected: Bool
    public let search: HexGridViewModel.SearchHighlight
}

/// Rows spanned by the search match to scroll into view.
public struct HexRevealTarget: Hashable, Sendable {
    public let matchOffset: Int
    public let firstRow: Int
    public let lastRow: Int
}

/// User intents emitted by the hex dump canvas.
public enum HexGridAction: Hashable, Sendable {
    /// Select the 8 bytes starting at a clicked offset and send them to the value inspector.
    case selectByte(offset: Int)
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
