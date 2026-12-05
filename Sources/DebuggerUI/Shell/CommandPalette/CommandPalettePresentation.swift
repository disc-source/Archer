import Foundation
import DebuggerCore

/// A command offered by the Cmd+K palette.
public enum PaletteCommand: Hashable, Sendable {
    case perspective(WorkspacePerspective)
    case stepOverInstruction
    case stepIntoInstruction
    case toggleMixedMode
    case toggleDocumentationColumn
    case toggleBytesColumn
    case resetColumns
    case monitorInfoMem
    case monitorSystemReset
    case connect
    case jumpDisassembly(Address)
    case inspectHex(Address)

    public var title: String {
        switch self {
        case .perspective(.sourceFirst): return "Switch to Source Perspective (⌘1)"
        case .perspective(.hybrid): return "Switch to Hybrid Perspective (⌘2)"
        case .perspective(.reversing): return "Switch to Low-Level Perspective (⌘3)"
        case .stepOverInstruction: return "Step Over Instruction (ni)"
        case .stepIntoInstruction: return "Step Into Instruction (si)"
        case .toggleMixedMode: return "Toggle Mixed Source/Disassembly"
        case .toggleDocumentationColumn: return "Toggle Documentation Column"
        case .toggleBytesColumn: return "Toggle Bytes Column"
        case .resetColumns: return "Reset Disassembly Columns"
        case .monitorInfoMem: return "QEMU Monitor: info mem"
        case .monitorSystemReset: return "QEMU Monitor: system_reset"
        case .connect: return "Connect / Switch Backend (⌘⇧C)"
        case .jumpDisassembly(let addr): return "Jump Disassembly to \(addr.shortHex)"
        case .inspectHex(let addr): return "Inspect Hex at \(addr.shortHex)"
        }
    }

    public var subtitle: String {
        switch self {
        case .perspective(.sourceFirst): return "Calm source-first layout"
        case .perspective(.hybrid): return "Synced Source + Disassembly + Registers"
        case .perspective(.reversing): return "Classic OllyDbg/x64dbg 4-pane layout"
        case .stepOverInstruction: return "Execute next machine instruction"
        case .stepIntoInstruction: return "Step into next machine instruction"
        case .toggleMixedMode: return "Interleave source lines inside disassembly"
        case .toggleDocumentationColumn: return "Show or hide instruction syntax & description in Disassembly"
        case .toggleBytesColumn: return "Show or hide raw instruction opcodes in Disassembly"
        case .resetColumns: return "Restore all default Disassembly columns"
        case .monitorInfoMem: return "Dump live MMU page table mappings"
        case .monitorSystemReset: return "Reset QEMU virtual machine"
        case .connect: return "Open backend connection dialog"
        case .jumpDisassembly: return "Follow address in Disassembly"
        case .inspectHex: return "Open address in Hex Dump"
        }
    }
}

extension PaletteCommand: Identifiable {
    public var id: Self { self }
}

/// Builds the palette's command list for a query.
public enum CommandPaletteModel {
    /// Fixed commands, in display order.
    public static let baseCommands: [PaletteCommand] = [
        .perspective(.sourceFirst),
        .perspective(.hybrid),
        .perspective(.reversing),
        .stepOverInstruction,
        .stepIntoInstruction,
        .toggleMixedMode,
        .toggleDocumentationColumn,
        .toggleBytesColumn,
        .resetColumns,
        .monitorInfoMem,
        .monitorSystemReset,
        .connect,
    ]

    /// A hex-address query adds "jump" / "inspect" commands first; then everything is
    /// filtered by case-insensitive title or subtitle match. Blank query returns all.
    public static func commands(query: String) -> [PaletteCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = baseCommands
        if let addr = Address(hexString: trimmed) {
            list.insert(contentsOf: [.jumpDisassembly(addr), .inspectHex(addr)], at: 0)
        }
        if trimmed.isEmpty { return list }
        return list.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }
}
