import DebuggerCore

/// A whole memory region (e.g. `.text`) shown in the disassembly pane instead of a window
/// around an address.
public struct DisassemblySection: Hashable, Sendable {
    public let name: String
    public let start: Address
    /// Exclusive.
    public let end: Address

    public init(name: String, start: Address, end: Address) {
        self.name = name
        self.start = start
        self.end = end
    }

    public init(region: MemoryRegion) {
        self.init(name: region.name, start: region.start, end: region.end)
    }

    public func contains(_ address: Address) -> Bool {
        address.rawValue >= start.rawValue && address.rawValue < end.rawValue
    }

    /// "start – end".
    public var rangeText: String { "\(start.shortHex) – \(end.shortHex)" }
}
