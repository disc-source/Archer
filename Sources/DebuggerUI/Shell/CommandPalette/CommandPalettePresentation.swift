import Foundation
import DebuggerCore

/// A command offered by the Cmd+K palette.
public enum PaletteCommand: Hashable, Sendable {
    case perspective(PerspectiveChoice)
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
        case .perspective(let p):
            return "Switch to \(p.title) Perspective" + (p.shortcut.map { " (⌘\($0))" } ?? "")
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
        case .perspective(let p): return p.subtitle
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
    /// Commands in display order: one per perspective, then the fixed ones.
    public static func baseCommands(perspectives: [PerspectiveChoice]) -> [PaletteCommand] {
        perspectives.map(PaletteCommand.perspective) + fixedCommands
    }

    public static let fixedCommands: [PaletteCommand] = [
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
    public static func commands(query: String, perspectives: [PerspectiveChoice]) -> [PaletteCommand] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var list = baseCommands(perspectives: perspectives)
        if let addr = Address(hexString: trimmed) {
            list.insert(contentsOf: [.jumpDisassembly(addr), .inspectHex(addr)], at: 0)
        }
        if trimmed.isEmpty { return list }
        return list.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed) || $0.subtitle.localizedCaseInsensitiveContains(trimmed)
        }
    }
}
