import Foundation
import DebuggerCore

/// Complete input for the disassembly canvas.
public struct DisassemblyCanvasModel: Equatable, Sendable {
    public let items: [DisassemblyItem]
    public let branchArrows: [BranchArrow]
    public let activePC: Address?
    public let selectedAddress: Address?
    public let highlightedSourceLine: Int?
    /// Operand token highlighted across all rows (case-insensitive).
    public let highlightedToken: String?
    public let breakpointAddresses: Set<Address>
    /// Live register values for operand hover tooltips.
    public let registers: [RegisterValue]
    public let visibleColumns: Set<DisassemblyColumn>
    public let architecture: TargetArchitecture
    public let syntax: DisassemblySyntax
    /// Hex digits shown in the Address column.
    public let addressWidth: Int
    /// Which optional context-menu actions the backend supports.
    public let canRunToCursor: Bool
    public let canSetProgramCounter: Bool
    public let canFollowInHex: Bool

    public init(
        items: [DisassemblyItem],
        branchArrows: [BranchArrow] = [],
        activePC: Address? = nil,
        selectedAddress: Address? = nil,
        highlightedSourceLine: Int? = nil,
        highlightedToken: String? = nil,
        breakpointAddresses: Set<Address> = [],
        registers: [RegisterValue] = [],
        visibleColumns: Set<DisassemblyColumn> = DisassemblyColumn.defaultVisible,
        architecture: TargetArchitecture = .aarch64,
        syntax: DisassemblySyntax = .intel,
        addressWidth: Int = 16,
        canRunToCursor: Bool = true,
        canSetProgramCounter: Bool = false,
        canFollowInHex: Bool = true
    ) {
        self.items = items
        self.branchArrows = branchArrows
        self.activePC = activePC
        self.selectedAddress = selectedAddress
        self.highlightedSourceLine = highlightedSourceLine
        self.highlightedToken = highlightedToken
        self.breakpointAddresses = breakpointAddresses
        self.registers = registers
        self.visibleColumns = visibleColumns
        self.architecture = architecture
        self.syntax = syntax
        self.addressWidth = addressWidth
        self.canRunToCursor = canRunToCursor
        self.canSetProgramCounter = canSetProgramCounter
        self.canFollowInHex = canFollowInHex
    }

    public static let empty = DisassemblyCanvasModel(items: [])

    public static func make(
        items: [DisassemblyItem],
        branchArrows: [BranchArrow],
        activePC: Address?,
        selectedAddress: Address?,
        highlightedSourceLine: Int?,
        highlightedToken: String?,
        breakpoints: [Breakpoint],
        registers: [RegisterValue],
        visibleColumns: Set<DisassemblyColumn>,
        architecture: TargetArchitecture,
        syntax: DisassemblySyntax,
        capabilities: BackendCapabilities
    ) -> DisassemblyCanvasModel {
        DisassemblyCanvasModel(
            items: items,
            branchArrows: branchArrows,
            activePC: activePC,
            selectedAddress: selectedAddress,
            highlightedSourceLine: highlightedSourceLine,
            highlightedToken: highlightedToken,
            breakpointAddresses: Set(breakpoints.compactMap(\.address)),
            registers: registers,
            visibleColumns: visibleColumns,
            architecture: architecture,
            syntax: syntax,
            addressWidth: architecture.hexAddressWidth,
            canRunToCursor: true,
            canSetProgramCounter: capabilities.contains(.setNextStatement),
            canFollowInHex: true
        )
    }

    /// Row index of the instruction at `pc`, used to auto-scroll when the PC moves.
    public static func row(ofInstructionAt pc: Address, in items: [DisassemblyItem]) -> Int? {
        items.firstIndex {
            if case .instruction(let ins) = $0.kind { return ins.address == pc }
            return false
        }
    }
}

/// User intents emitted by the disassembly canvas.
public enum DisassemblyCanvasAction: Hashable, Sendable {
    case selectInstruction(DisassemblyInstruction)
    case toggleBreakpoint(Address)
    /// nil clears the highlight.
    case highlightToken(String?)
    case followAddress(Address)
    case runToAddress(Address)
    case setProgramCounter(Address)
    case followInHex(Address)
    case toggleColumn(DisassemblyColumn)
    case resetColumns
}

// MARK: - Pure helpers used by the AppKit views

enum DisassemblyCanvasLayout {
    /// 0-based row under a vertical position, or nil when outside the listing.
    static func row(atY y: CGFloat, rowHeight: CGFloat, rowCount: Int) -> Int? {
        let row = Int(y / rowHeight)
        return (row >= 0 && row < rowCount) ? row : nil
    }
}

/// Instruction documentation for every instruction, keyed by address.
enum DisassemblyDocumentation {
    static func map(
        items: [DisassemblyItem], architecture: TargetArchitecture, syntax: DisassemblySyntax
    ) -> [Address: InstructionDocumentation] {
        var docMap: [Address: InstructionDocumentation] = [:]
        docMap.reserveCapacity(items.count)
        for item in items {
            if case .instruction(let ins) = item.kind,
               let doc = InstructionDocumentationProvider.lookup(instruction: ins, architecture: architecture, syntax: syntax) {
                docMap[ins.address] = doc
            }
        }
        return docMap
    }
}

/// Maps an operand token to the live register it names, following common aliases.
struct DisassemblyRegisterResolver {
    private let registersByLowerName: [String: RegisterValue]

    private static let x86Aliases: [String: String] = [
        "eax": "rax", "ebx": "rbx", "ecx": "rcx", "edx": "rdx",
        "esi": "rsi", "edi": "rdi", "ebp": "rbp", "esp": "rsp"
    ]

    init(registers: [RegisterValue]) {
        var map: [String: RegisterValue] = [:]
        map.reserveCapacity(registers.count)
        for reg in registers {
            map[reg.name.lowercased()] = reg
        }
        registersByLowerName = map
    }

    func register(forToken token: String) -> RegisterValue? {
        var key = token.lowercased()
        if key.hasPrefix("%") || key.hasPrefix("$") {
            key.removeFirst()
        }
        if let direct = registersByLowerName[key] { return direct }
        // AArch64 32-bit wN -> xN and fp/lr aliases
        if key == "fp", let r = registersByLowerName["x29"] { return r }
        if key == "lr", let r = registersByLowerName["x30"] { return r }
        if key.hasPrefix("w"), let idx = Int(key.dropFirst()), idx >= 0, idx <= 30,
           let r = registersByLowerName["x\(idx)"] {
            return r
        }
        // x86 32-bit sub-registers -> 64-bit parents
        if let parent = Self.x86Aliases[key], let r = registersByLowerName[parent] {
            return r
        }
        return nil
    }
}

enum DisassemblyTooltip {
    static func register(token: String, register reg: RegisterValue, pointerWidthBytes: Int) -> String {
        var lines = ["\(token) (\(reg.name)) = \(reg.formattedValue(pointerWidthBytes: pointerWidthBytes))"]
        if let val = reg.numericValue {
            lines.append("dec: \(val)  (signed: \(Int64(bitPattern: val)))")
        }
        if let note = reg.annotation, !note.isEmpty {
            lines.append(note)
        }
        return lines.joined(separator: "\n")
    }

    static func documentation(_ doc: InstructionDocumentation) -> String {
        var lines = ["\(doc.mnemonic) — \(doc.summary)", "Syntax: \(doc.syntax)"]
        if let details = doc.details, !details.isEmpty {
            lines.append(details)
        }
        return lines.joined(separator: "\n")
    }
}

/// Visual class of an operand token.
enum OperandTokenKind: Equatable {
    case immediate      // 0x…, #…, $…
    case punctuation    // single non-alphanumeric character
    case identifier     // registers, symbols

    init(_ token: String) {
        let lower = token.lowercased()
        if lower.hasPrefix("0x") || lower.hasPrefix("#") || lower.hasPrefix("$") {
            self = .immediate
        } else if token.count == 1, let c = token.first, !c.isLetter, !c.isNumber {
            self = .punctuation
        } else {
            self = .identifier
        }
    }
}

/// Visual class of a mnemonic.
enum MnemonicKind: Equatable {
    case `return`, call, branch, compare, system, other

    init(_ mnemonic: String) {
        let m = mnemonic.lowercased()
        if m == "ret" || m == "eret" || m == "iretq" {
            self = .return
        } else if m == "call" || m == "bl" || m == "blr" {
            self = .call
        } else if m.hasPrefix("j") || m == "b" || m.hasPrefix("b.") || m.hasPrefix("cb") || m.hasPrefix("tb") {
            self = .branch
        } else if m.hasPrefix("cmp") || m.hasPrefix("tst") || m.hasPrefix("test") {
            self = .compare
        } else if m == "dsb" || m == "isb" || m == "tlbi" || m == "msr" || m == "mrs" {
            self = .system
        } else {
            self = .other
        }
    }
}

enum DisassemblyTokenHighlight {
    /// The highlight after clicking `clicked`: clicking the highlighted token clears it,
    /// clicking another token selects it, punctuation is ignored (returns `current`).
    static func toggled(clicked: String, current: String?) -> String? {
        guard OperandTokenKind(clicked) != .punctuation else { return current }
        return current?.lowercased() == clicked.lowercased() ? nil : clicked
    }
}

enum DisassemblyRowText {
    /// "  main.c:42  int x = 0;" label for interleaved source header rows.
    static func sourceHeader(file: String, line: Int, text: String?) -> String {
        "  \((file as NSString).lastPathComponent):\(line)  \(text?.trimmingCharacters(in: .whitespaces) ?? "")"
    }

    /// "<fn>" or "<fn+0x1c>" symbol label for the Comments column.
    static func symbol(function fn: String, offset: Int?) -> String {
        guard let off = offset, off != 0 else { return "<\(fn)>" }
        return "<\(fn)+0x\(String(off, radix: 16))>"
    }

    /// Taken / not-taken badge for an evaluated non-call branch at `address`.
    static func branchBadge(for address: Address, arrows: [BranchArrow]) -> (text: String, isTaken: Bool)? {
        guard let arrow = arrows.first(where: { $0.sourceAddress == address && $0.kind != .call && $0.evaluation != .unknown })
        else { return nil }
        let isTaken = arrow.evaluation == .taken
        return (isTaken ? "✓ TAKEN" : "✗ NOT TAKEN", isTaken)
    }

    /// True when `row` starts a different function than the nearest instruction above it (within 3 rows).
    static func startsNewFunction(at row: Int, in items: [DisassemblyItem]) -> Bool {
        guard row > 0, case .instruction(let ins) = items[row].kind, let fn = ins.functionName, !fn.isEmpty else {
            return false
        }
        for back in stride(from: row - 1, through: max(0, row - 3), by: -1) {
            if case .instruction(let prev) = items[back].kind {
                return prev.functionName.map { $0 != fn } ?? false
            }
        }
        return false
    }
}

/// Items shown by the instruction right-click menu.
struct DisassemblyContextMenuModel: Equatable {
    let breakpointTitle: String
    let showsRunToCursor: Bool
    let showsSetProgramCounter: Bool
    /// Branch/call target to follow, if the instruction has one.
    let followTarget: Address?
    let followTitle: String?
    let hexTitle: String?

    init(instruction ins: DisassemblyInstruction, model: DisassemblyCanvasModel) {
        let addr = ins.address.shortHex
        breakpointTitle = model.breakpointAddresses.contains(ins.address)
            ? "Remove Breakpoint (\(addr))" : "Add Breakpoint (\(addr))"
        showsRunToCursor = model.canRunToCursor
        showsSetProgramCounter = model.canSetProgramCounter
        followTarget = model.branchArrows.first { $0.sourceAddress == ins.address }?.targetAddress
        followTitle = followTarget.map { "Follow Target (\($0.shortHex))" }
        hexTitle = model.canFollowInHex ? "Inspect in Hex Dump (\(addr))" : nil
    }
}

/// One entry in the column header's show/hide menu.
public struct DisassemblyColumnMenuItem: Hashable, Sendable {
    public let column: DisassemblyColumn
    public let isVisible: Bool
    /// The last visible column cannot be hidden.
    public let isEnabled: Bool

    public static func items(visibleColumns: Set<DisassemblyColumn>) -> [DisassemblyColumnMenuItem] {
        let activeCount = DisassemblyColumn.orderedVisible(from: visibleColumns).count
        return DisassemblyColumn.allCases.map { col in
            let isVisible = visibleColumns.contains(col)
            return DisassemblyColumnMenuItem(column: col, isVisible: isVisible, isEnabled: !(isVisible && activeCount <= 1))
        }
    }
}
