import DebuggerCore

/// Display-ready data for one memory-map region row.
public struct MemoryRegionRowModel: Identifiable, Hashable, Sendable {
    public let id: String
    /// "RWX"-style permission badge.
    public let permissionsBadge: String
    /// Executable regions get a distinct badge color and a "Disasm" action.
    public let isExecutable: Bool
    /// "start – end".
    public let rangeText: String
    public let name: String
    /// "phys: 0x…", present only when the physical base is known.
    public let physicalText: String?
    /// Region bounds; `end` is exclusive.
    public let start: Address
    public let end: Address
    /// What the Disasm action lists: the whole region. Executable regions only.
    public let section: DisassemblySection?

    public init(
        id: String,
        permissionsBadge: String,
        isExecutable: Bool,
        rangeText: String,
        name: String,
        physicalText: String? = nil,
        start: Address,
        end: Address,
        section: DisassemblySection? = nil
    ) {
        self.id = id
        self.permissionsBadge = permissionsBadge
        self.isExecutable = isExecutable
        self.rangeText = rangeText
        self.name = name
        self.physicalText = physicalText
        self.start = start
        self.end = end
        self.section = isExecutable ? section : nil
    }

    public init(region: MemoryRegion) {
        self.init(
            id: region.id,
            permissionsBadge: region.permissions.badge,
            isExecutable: region.permissions.contains(.execute),
            rangeText: "\(region.start.shortHex) – \(region.end.shortHex)",
            name: region.name,
            physicalText: region.physicalBase.map { "phys: \($0.shortHex)" },
            start: region.start,
            end: region.end,
            section: DisassemblySection(region: region)
        )
    }
}

/// Complete input for the memory map panel view.
public struct MemoryMapPanelModel: Hashable, Sendable {
    public let rows: [MemoryRegionRowModel]

    public static let empty = MemoryMapPanelModel(rows: [])

    public init(rows: [MemoryRegionRowModel]) {
        self.rows = rows
    }

    public static func make(regions: [MemoryRegion]) -> MemoryMapPanelModel {
        MemoryMapPanelModel(rows: regions.map(MemoryRegionRowModel.init(region:)))
    }
}

/// Outcome of the address search field: which rows contain the typed address.
public enum MemoryMapSearchResult: Hashable, Sendable {
    /// Nothing typed.
    case empty
    /// Not a hex address.
    case invalid
    case noMatch(Address)
    /// Ids of the rows whose range contains the address, in list order.
    case matches(Address, rowIDs: [String])

    /// Range check of `query` against every row (`start` inclusive, `end` exclusive).
    public static func search(_ query: String, in rows: [MemoryRegionRowModel]) -> MemoryMapSearchResult {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        // Accept GDB / LLDB spellings such as "0xffff`8000_0010" as well as plain hex.
        guard let address = Address(hexString: trimmed.filter { $0 != "_" && $0 != "`" && $0 != "'" }) else {
            return .invalid
        }
        let ids = rows.filter { address >= $0.start && address < $0.end }.map(\.id)
        return ids.isEmpty ? .noMatch(address) : .matches(address, rowIDs: ids)
    }

    public var matchedRowIDs: Set<String> {
        if case .matches(_, let ids) = self { return Set(ids) }
        return []
    }

    /// The first matching row, to scroll to.
    public var firstMatchID: String? {
        if case .matches(_, let ids) = self { return ids.first }
        return nil
    }

    /// Status shown beside the field; nil when there is nothing to say.
    public var statusText: String? {
        switch self {
        case .empty: nil
        case .invalid: "Not a hex address"
        case .noMatch(let address): "No region contains \(address.shortHex)"
        case .matches(_, let ids): ids.count == 1 ? "1 region" : "\(ids.count) regions"
        }
    }

    public var isFailure: Bool {
        switch self {
        case .invalid, .noMatch: true
        case .empty, .matches: false
        }
    }
}

/// User intents emitted by the memory map panel.
public enum MemoryMapPanelAction: Hashable, Sendable {
    /// Show `count` bytes from `address` in the hex dump.
    case showHex(address: Address, count: Int)
    /// List every instruction of the section (a region or a chosen part of it) in the disassembly pane.
    case disassembleSection(DisassemblySection)
}

// MARK: - Range selection

/// What a range picked from a memory-map row is loaded into.
public enum MemoryRangeKind: Hashable, Sendable {
    case hex
    case disassembly

    /// Bytes the range starts with when the popover opens.
    public var defaultLength: UInt64 {
        switch self {
        case .hex: 256
        case .disassembly: 16 * 1024
        }
    }

    /// Hard cap on the range length, or nil for none. Hex reads are a single backend request.
    public var maxLength: UInt64? {
        switch self {
        case .hex: 64 * 1024
        case .disassembly: nil
        }
    }

    /// Length shortcuts offered in the popover (each clamped to the region).
    public var presetLengths: [UInt64] {
        switch self {
        case .hex: [256, 4 * 1024, 64 * 1024]
        case .disassembly: [4 * 1024, 16 * 1024, 64 * 1024, 1024 * 1024]
        }
    }

    public var title: String {
        switch self {
        case .hex: "Hex Dump Range"
        case .disassembly: "Disassembly Range"
        }
    }

    public var confirmTitle: String {
        switch self {
        case .hex: "Show Hex"
        case .disassembly: "Disassemble"
        }
    }
}

/// The start / end typed into the range popover of a memory-map row; `end` is exclusive.
public struct MemoryRangeDraft: Hashable, Sendable {
    public let kind: MemoryRangeKind
    public let regionName: String
    public let regionStart: Address
    /// Exclusive.
    public let regionEnd: Address
    public var startText: String
    public var endText: String

    /// Starts at the region start, `kind.defaultLength` long (clamped to the region).
    public init(kind: MemoryRangeKind, regionName: String, regionStart: Address, regionEnd: Address) {
        self.kind = kind
        self.regionName = regionName
        self.regionStart = regionStart
        self.regionEnd = regionEnd
        self.startText = regionStart.shortHex
        self.endText = ""
        self.endText = Self.end(from: regionStart, length: kind.defaultLength, limit: regionEnd).shortHex
    }

    public init(kind: MemoryRangeKind, row: MemoryRegionRowModel) {
        self.init(kind: kind, regionName: row.name, regionStart: row.start, regionEnd: row.end)
    }

    public var regionLength: UInt64 { regionEnd.rawValue &- regionStart.rawValue }
    public var parsedStart: Address? { Address(hexString: startText) }
    public var parsedEnd: Address? { Address(hexString: endText) }

    /// Why the typed range can't be loaded, or nil when it can.
    public var validationMessage: String? {
        guard let start = parsedStart else { return "Start is not a hex address" }
        guard let end = parsedEnd else { return "End is not a hex address" }
        guard start >= regionStart, end <= regionEnd else {
            return "Range must lie within \(regionStart.shortHex) – \(regionEnd.shortHex)"
        }
        guard start < end else { return "End must be after start" }
        if let max = kind.maxLength, end.rawValue - start.rawValue > max {
            return "At most \(Self.sizeText(max)) at a time"
        }
        return nil
    }

    public var isValid: Bool { validationMessage == nil }

    /// Length of the typed range, when both ends parse and are ordered.
    public var length: UInt64? {
        guard let start = parsedStart, let end = parsedEnd, start < end else { return nil }
        return end.rawValue - start.rawValue
    }

    /// e.g. "4 KiB (4096 bytes)".
    public var lengthText: String {
        guard let length else { return "—" }
        return length >= 1024 ? "\(Self.sizeText(length)) (\(length) bytes)" : Self.sizeText(length)
    }

    /// Fraction of the region before / covered by the typed range, for the range bar (0...1 each).
    public var fractions: (lead: Double, span: Double)? {
        guard let start = parsedStart, let end = parsedEnd, regionLength > 0,
              start >= regionStart, end <= regionEnd, start < end else { return nil }
        let total = Double(regionLength)
        return (Double(start.rawValue - regionStart.rawValue) / total, Double(end.rawValue - start.rawValue) / total)
    }

    /// Keeps the typed start (or the region start when it doesn't parse) and sets the end `length` bytes on.
    public mutating func applyLength(_ length: UInt64) {
        var start = parsedStart ?? regionStart
        if start < regionStart || start >= regionEnd { start = regionStart }
        startText = start.shortHex
        endText = Self.end(from: start, length: length, limit: regionEnd).shortHex
    }

    /// Selects the whole region, or as much of it from the start as `kind.maxLength` allows.
    public mutating func selectWholeRegion() {
        startText = regionStart.shortHex
        endText = Self.end(from: regionStart, length: kind.maxLength ?? regionLength, limit: regionEnd).shortHex
    }

    /// Whether the whole region fits within `kind.maxLength`.
    public var wholeRegionFits: Bool { kind.maxLength.map { regionLength <= $0 } ?? true }

    /// The action this range loads, or nil while invalid.
    public var action: MemoryMapPanelAction? {
        guard isValid, let start = parsedStart, let end = parsedEnd else { return nil }
        switch kind {
        case .hex:
            return .showHex(address: start, count: Int(end.rawValue - start.rawValue))
        case .disassembly:
            return .disassembleSection(DisassemblySection(name: regionName, start: start, end: end))
        }
    }

    // MARK: Helpers

    static func end(from start: Address, length: UInt64, limit: Address) -> Address {
        let (sum, overflow) = start.rawValue.addingReportingOverflow(length)
        return Address(overflow ? limit.rawValue : min(sum, limit.rawValue))
    }

    /// "256 B", "4 KiB", "1.5 MiB".
    public static func sizeText(_ bytes: UInt64) -> String {
        let units = ["B", "KiB", "MiB", "GiB", "TiB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1024, unit < units.count - 1 {
            value /= 1024
            unit += 1
        }
        if unit == 0 { return "\(bytes) B" }
        let rounded = (value * 10).rounded() / 10
        return rounded == rounded.rounded()
            ? "\(Int(rounded)) \(units[unit])"
            : String(format: "%.1f %@", rounded, units[unit])
    }
}
