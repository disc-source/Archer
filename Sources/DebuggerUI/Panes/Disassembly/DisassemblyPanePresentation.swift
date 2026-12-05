import Foundation
import DebuggerCore

/// Complete input for the disassembly pane header (the canvas has its own model).
public struct DisassemblyPaneModel: Equatable, Sendable {
    /// Function badge text; nil hides the badge.
    public let functionName: String?
    public let includeRelated: Bool
    /// PC for the "jump to PC" button; nil hides it.
    public let pc: Address?
    public let showsSyntaxPicker: Bool
    public let syntax: DisassemblySyntax
    public let mode: DisassemblyMode
    /// Rows of the Columns popover.
    let columnItems: [DisassemblyColumnMenuItem]

    init(functionName: String?, includeRelated: Bool, pc: Address?, showsSyntaxPicker: Bool,
         syntax: DisassemblySyntax, mode: DisassemblyMode, columnItems: [DisassemblyColumnMenuItem]) {
        self.functionName = functionName
        self.includeRelated = includeRelated
        self.pc = pc
        self.showsSyntaxPicker = showsSyntaxPicker
        self.syntax = syntax
        self.mode = mode
        self.columnItems = columnItems
    }

    public static func make(
        pc: Address?,
        items: [DisassemblyItem],
        frames: [StackFrame],
        includeRelated: Bool,
        architecture: TargetArchitecture,
        syntax: DisassemblySyntax,
        mode: DisassemblyMode,
        visibleColumns: Set<DisassemblyColumn>
    ) -> DisassemblyPaneModel {
        DisassemblyPaneModel(
            functionName: activeFunctionName(pc: pc, items: items, frames: frames),
            includeRelated: includeRelated,
            pc: pc,
            showsSyntaxPicker: showsSyntaxPicker(for: architecture),
            syntax: syntax,
            mode: mode,
            columnItems: DisassemblyColumnMenuItem.items(visibleColumns: visibleColumns)
        )
    }

    /// Function of the instruction at the PC, else the innermost frame's function.
    /// Returns nil for empty or unknown ("??") names.
    public static func activeFunctionName(pc: Address?, items: [DisassemblyItem], frames: [StackFrame]) -> String? {
        var name: String?
        if let pc {
            for item in items {
                if case .instruction(let ins) = item.kind, ins.address == pc, let fn = ins.functionName, !fn.isEmpty {
                    name = fn
                    break
                }
            }
        }
        let resolved = name ?? frames.first?.functionName
        guard let resolved, !resolved.isEmpty, resolved != "??" else { return nil }
        return resolved
    }

    /// Intel / AT&T only applies to x86 targets.
    public static func showsSyntaxPicker(for architecture: TargetArchitecture) -> Bool {
        architecture == .x86_64 || architecture == .x86_32 || architecture == .x86_16
    }
}

/// User intents emitted by the disassembly pane header.
public enum DisassemblyPaneAction: Hashable, Sendable {
    case toggleRelated
    case jumpTo(Address)
    case setSyntax(DisassemblySyntax)
    case setMode(DisassemblyMode)
    case setColumn(DisassemblyColumn, visible: Bool)
    case showAllColumns
    case resetColumns
}
