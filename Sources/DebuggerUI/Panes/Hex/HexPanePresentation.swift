import Foundation
import DebuggerCore

/// What the hex address field resolves to on submit.
public enum HexNavigationTarget: Hashable, Sendable {
    case address(Address)
    /// Not a literal address: locked as an expression re-evaluated on each refresh (e.g. `x0`).
    case expression(String)

    public static func parse(_ input: String) -> HexNavigationTarget {
        if let address = Address(hexString: input) { return .address(address) }
        return .expression(input)
    }
}

/// Parses user-typed byte strings such as "90 90", "0x90,0x91" or "deadbeef".
public enum HexBytesParser {
    /// nil for empty input, odd digit count, or non-hex characters.
    public static func parse(_ input: String) -> Data? {
        let cleaned = input
            .replacingOccurrences(of: "0x", with: "")
            .replacingOccurrences(of: "0X", with: "")
            .filter { !$0.isWhitespace && $0 != "," }
        guard !cleaned.isEmpty, cleaned.count % 2 == 0 else { return nil }
        var bytes = Data()
        bytes.reserveCapacity(cleaned.count / 2)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            let next = cleaned.index(idx, offsetBy: 2)
            guard let byte = UInt8(cleaned[idx..<next], radix: 16) else { return nil }
            bytes.append(byte)
            idx = next
        }
        return bytes
    }
}

/// The "Patch Memory Bytes" form input.
public struct MemoryPatchDraft: Hashable, Sendable {
    public var address: String
    public var bytes: String

    public init(address: String = "", bytes: String = "") {
        self.address = address
        self.bytes = bytes
    }

    public var parsedAddress: Address? { Address(hexString: address) }
    public var parsedBytes: Data? { HexBytesParser.parse(bytes) }
    public var isValid: Bool { parsedAddress != nil && parsedBytes != nil }

    /// Pre-fill: the inspected selection when it is an address label, else the hex view base.
    public static func defaultAddress(inspectorLabel: String, base: Address) -> String {
        inspectorLabel.hasPrefix("0x") ? inspectorLabel : base.shortHex
    }
}

/// Everything the hex pane renders: header, search bar and grid, already decided.
public struct HexPaneModel: Hashable, Sendable {
    public let baseAddressText: String
    /// How much is read at the base, e.g. "256 B" or "4 KiB".
    public let byteCountText: String
    /// Virtual / physical picker; nil hides it.
    public let memorySpacePicker: Choice?
    public let showsPatchButton: Bool
    public let canPatch: Bool
    public let defaultPatchAddress: String
    /// Search field contents.
    public let searchQuery: HexSearchQuery
    /// "3 of 12", "No matches"…; nil when nothing is typed.
    public let searchStatusText: String?
    /// Whether the status reports a problem (invalid input, no matches).
    public let searchFailed: Bool
    /// Enables the previous / next match buttons.
    public let canStepMatches: Bool
    public let grid: HexGridViewModel

    /// A segmented picker: options in order, one selected.
    public struct Choice: Hashable, Sendable {
        public struct Option: Identifiable, Hashable, Sendable {
            public let id: String
            public let title: String
            public let action: HexPaneAction
        }

        public let options: [Option]
        public let selectedID: String

        public func action(for id: String) -> HexPaneAction? {
            options.first { $0.id == id }?.action
        }
    }

    public var showsMemorySpacePicker: Bool { memorySpacePicker != nil }

    public init(baseAddressText: String, byteCountText: String = "", memorySpacePicker: Choice?,
                showsPatchButton: Bool, canPatch: Bool, defaultPatchAddress: String,
                searchQuery: HexSearchQuery = HexSearchQuery(), searchStatusText: String? = nil,
                searchFailed: Bool = false, canStepMatches: Bool = false, grid: HexGridViewModel = .empty) {
        self.baseAddressText = baseAddressText
        self.byteCountText = byteCountText
        self.memorySpacePicker = memorySpacePicker
        self.showsPatchButton = showsPatchButton
        self.canPatch = canPatch
        self.defaultPatchAddress = defaultPatchAddress
        self.searchQuery = searchQuery
        self.searchStatusText = searchStatusText
        self.searchFailed = searchFailed
        self.canStepMatches = canStepMatches
        self.grid = grid
    }

    public static func make(
        baseAddress: Address,
        byteCount: Int = MemoryStore.defaultHexByteCount,
        memorySpace: MemorySpace,
        capabilities: BackendCapabilities,
        isPaused: Bool,
        inspectorLabel: String,
        searchQuery: HexSearchQuery = HexSearchQuery(),
        searchMatches: [Int] = [],
        searchIndex: Int? = nil,
        chunk: MemoryChunk? = nil,
        changedOffsets: Set<Int> = [],
        selectedOffset: Int? = nil,
        architecture: TargetArchitecture = .aarch64
    ) -> HexPaneModel {
        let currentMatch = searchIndex.flatMap { searchMatches.indices.contains($0) ? searchMatches[$0] : nil }
        return HexPaneModel(
            baseAddressText: baseAddress.shortHex,
            byteCountText: MemoryRangeDraft.sizeText(UInt64(max(0, byteCount))),
            memorySpacePicker: capabilities.contains(.physicalMemoryRead)
                ? Choice(options: MemorySpace.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, action: .setMemorySpace($0)) },
                         selectedID: memorySpace.rawValue)
                : nil,
            showsPatchButton: capabilities.contains(.memoryWrite),
            canPatch: isPaused,
            defaultPatchAddress: MemoryPatchDraft.defaultAddress(inspectorLabel: inspectorLabel, base: baseAddress),
            searchQuery: searchQuery,
            searchStatusText: HexSearch.statusText(query: searchQuery, matchCount: searchMatches.count,
                                                   currentIndex: searchIndex, hasMemory: chunk != nil),
            searchFailed: !searchQuery.isEmpty && searchMatches.isEmpty,
            canStepMatches: searchMatches.count > 1,
            grid: .make(chunk: chunk, changedOffsets: changedOffsets, architecture: architecture,
                        searchMatches: searchMatches, searchLength: searchQuery.pattern?.count ?? 0,
                        currentMatchOffset: currentMatch, selectedOffset: selectedOffset)
        )
    }
}

/// User intents emitted by the hex pane: header and search bar, and the grid wrapped in `.grid`.
public enum HexPaneAction: Hashable, Sendable {
    /// Text typed in the address field: a literal address, or an expression to lock to.
    case navigate(input: String)
    case setMemorySpace(MemorySpace)
    /// The patch form as submitted; ignored unless it parses.
    case writeMemory(MemoryPatchDraft)
    /// Search the loaded bytes.
    case search(HexSearchQuery)
    case nextMatch
    case previousMatch
    case grid(HexGridAction)
}
