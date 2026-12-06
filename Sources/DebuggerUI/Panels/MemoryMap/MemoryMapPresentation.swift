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
    /// Navigation target for the Hex action.
    public let start: Address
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
        section: DisassemblySection? = nil
    ) {
        self.id = id
        self.permissionsBadge = permissionsBadge
        self.isExecutable = isExecutable
        self.rangeText = rangeText
        self.name = name
        self.physicalText = physicalText
        self.start = start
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

/// User intents emitted by the memory map panel.
public enum MemoryMapPanelAction: Hashable, Sendable {
    case followInHex(Address)
    /// List every instruction of the region in the disassembly pane.
    case disassembleSection(DisassemblySection)
}
