import Foundation
import DebuggerCore

// MARK: - View model

/// Everything the disassembly canvas draws, already decided: text, style roles, tooltips,
/// menus and arrow geometry. Views render it and emit `DisassemblyAction`s; they never
/// look at `DisassemblyItem`, registers, branch analysis or instruction documentation.
public struct DisassemblyViewModel: Equatable, Sendable {
    public let rows: [DisassemblyRowViewModel]
    public let arrows: [JumpArrowViewModel]
    public let visibleColumns: Set<DisassemblyColumn>
    /// Rows of the column header's show/hide menu.
    public let columnMenu: [DisassemblyColumnMenuItem]
    /// Hex digits in the Address column, used to size it.
    public let addressWidth: Int
    /// Row of the instruction at the PC, for auto-scroll.
    public let activeRow: Int?
    /// Row of the selected instruction, for auto-scroll.
    public let selectedRow: Int?

    public init(
        rows: [DisassemblyRowViewModel] = [],
        arrows: [JumpArrowViewModel] = [],
        visibleColumns: Set<DisassemblyColumn> = DisassemblyColumn.defaultVisible,
        addressWidth: Int = 16,
        activeRow: Int? = nil,
        selectedRow: Int? = nil
    ) {
        self.rows = rows
        self.arrows = arrows
        self.visibleColumns = visibleColumns
        self.columnMenu = DisassemblyColumnMenuItem.items(visibleColumns: visibleColumns)
        self.addressWidth = addressWidth
        self.activeRow = activeRow
        self.selectedRow = selectedRow
    }

    public static let empty = DisassemblyViewModel()

    /// Address of the instruction at the PC, when it is in the listing.
    public var activeAddress: Address? { activeRow.flatMap { rows[$0].instruction?.address } }
}

/// One listing row: an interleaved source line or an instruction.
public struct DisassemblyRowViewModel: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        /// Pre-formatted "  file.c:42  code" label.
        case sourceHeader(String)
        case instruction(DisassemblyInstructionRowViewModel)
    }

    public let id: String
    public let content: Content

    public init(id: String, content: Content) {
        self.id = id
        self.content = content
    }

    public var instruction: DisassemblyInstructionRowViewModel? {
        if case .instruction(let row) = content { return row }
        return nil
    }
}

public struct DisassemblyInstructionRowViewModel: Equatable, Sendable {
    public let address: Address
    /// Address column text (zero-padded hex, no prefix).
    public let addressText: String
    public let opcodes: String
    public let mnemonic: String
    public let mnemonicStyle: MnemonicKind
    /// Tooltip over the Mnemonic and Documentation columns.
    public let mnemonicTooltip: String?
    public let operands: [DisassemblyOperandToken]
    /// Documentation column; nil leaves it blank.
    public let documentation: DisassemblyDocumentationText?
    /// Taken / not-taken pill in the Comments column.
    public let branchBadge: DisassemblyBranchBadge?
    /// Comments column text after the badge: "; comment" or "<fn+0x1c>".
    public let trailing: DisassemblyTrailingText?

    public let isActive: Bool
    public let isSelected: Bool
    public let matchesHighlightedSourceLine: Bool
    public let hasBreakpoint: Bool
    /// Draw a function separator above this row.
    public let startsNewFunction: Bool

    /// Action for a plain click on the row.
    public let selectAction: DisassemblyAction
    /// Action for a click in the breakpoint gutter.
    public let breakpointAction: DisassemblyAction
    /// Action for a double-click or ⌘-click; nil when there is no branch target.
    public let followAction: DisassemblyAction?
    /// Right-click menu, already filtered by backend capabilities.
    public let menu: [DisassemblyMenuEntry]

    public var operandsText: String { operands.map(\.text).joined() }
}

/// One clickable piece of the Operands column.
public struct DisassemblyOperandToken: Equatable, Sendable {
    public let text: String
    public let style: OperandTokenKind
    public let isHighlighted: Bool
    /// Live register value when the token names a register.
    public let tooltip: String?
    /// Highlight change when clicked; nil for punctuation.
    public let clickAction: DisassemblyAction?
}

public struct DisassemblyDocumentationText: Equatable, Sendable {
    public let syntax: String
    public let summary: String
}

public struct DisassemblyBranchBadge: Equatable, Sendable {
    public let text: String
    public let isTaken: Bool
}

public enum DisassemblyTrailingText: Equatable, Sendable {
    case comment(String)
    case symbol(String)
}

public enum DisassemblyMenuEntry: Equatable, Sendable {
    case item(title: String, action: DisassemblyAction)
    case separator
}

/// A gutter arrow in row coordinates, with its look decided.
public struct JumpArrowViewModel: Identifiable, Equatable, Sendable {
    public enum Role: Equatable, Sendable {
        case call
        case forward
        case backward
        /// Evaluated as not taken (only shown as such while active).
        case notTaken
    }

    public let id: String
    public let sourceRow: Int
    /// Row the arrow ends at; for a target outside the listing, the first or last row.
    public let endRow: Int
    public let lane: Int
    public let role: Role
    /// Starts at the PC or the selected instruction.
    public let isActive: Bool
    public let isDashed: Bool
    /// Draw an arrowhead at `endRow` (the target is in the listing).
    public let hasArrowhead: Bool
    /// A call whose target is outside the listing: draw a short stub instead of a full arrow.
    public let isOffListingStub: Bool
    /// Stub direction: up toward lower addresses.
    public let pointsUp: Bool
}

// MARK: - Actions

/// User intents emitted by the disassembly canvas and its column header.
public enum DisassemblyAction: Hashable, Sendable {
    case select(Address)
    case toggleBreakpoint(Address)
    /// nil clears the highlight.
    case highlightToken(String?)
    case followAddress(Address)
    case runToAddress(Address)
    case setProgramCounter(Address)
    case followInHex(Address)
    case copyToPasteboard(String)
    case toggleColumn(DisassemblyColumn)
    case resetColumns
}

// MARK: - Building from models

extension DisassemblyViewModel {
    /// The one place disassembly models become a view model. Pure: same inputs, same output.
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
    ) -> DisassemblyViewModel {
        let context = RowContext(
            arrows: branchArrows,
            activePC: activePC,
            selectedAddress: selectedAddress,
            highlightedSourceLine: highlightedSourceLine,
            highlightedToken: highlightedToken?.lowercased(),
            breakpointAddresses: Set(breakpoints.compactMap(\.address)),
            registers: DisassemblyRegisterResolver(registers: registers),
            pointerWidthBytes: architecture.pointerWidthBytes,
            addressWidth: architecture.hexAddressWidth,
            architecture: architecture,
            syntax: syntax,
            canSetProgramCounter: capabilities.contains(.setNextStatement)
        )

        var rows: [DisassemblyRowViewModel] = []
        rows.reserveCapacity(items.count)
        var activeRow: Int?
        var selectedRow: Int?
        for (index, item) in items.enumerated() {
            switch item.kind {
            case .sourceHeader(let file, let line, let text):
                rows.append(DisassemblyRowViewModel(
                    id: item.id, content: .sourceHeader(DisassemblyRowText.sourceHeader(file: file, line: line, text: text))))
            case .instruction(let ins):
                if activeRow == nil, ins.address == activePC { activeRow = index }
                if selectedRow == nil, ins.address == selectedAddress { selectedRow = index }
                rows.append(DisassemblyRowViewModel(
                    id: item.id, content: .instruction(context.row(for: ins, at: index, in: items))))
            }
        }

        let arrows = branchArrows.map {
            JumpArrowViewModel(arrow: $0, rowCount: items.count, activePC: activePC, selectedAddress: selectedAddress)
        }

        return DisassemblyViewModel(
            rows: rows,
            arrows: arrows,
            visibleColumns: visibleColumns,
            addressWidth: context.addressWidth,
            activeRow: activeRow,
            selectedRow: selectedRow
        )
    }

    private struct RowContext {
        let arrows: [BranchArrow]
        let activePC: Address?
        let selectedAddress: Address?
        let highlightedSourceLine: Int?
        /// Lower-cased.
        let highlightedToken: String?
        let breakpointAddresses: Set<Address>
        let registers: DisassemblyRegisterResolver
        let pointerWidthBytes: Int
        let addressWidth: Int
        let architecture: TargetArchitecture
        let syntax: DisassemblySyntax
        let canSetProgramCounter: Bool

        func row(for ins: DisassemblyInstruction, at index: Int, in items: [DisassemblyItem]) -> DisassemblyInstructionRowViewModel {
            let doc = InstructionDocumentationProvider.lookup(instruction: ins, architecture: architecture, syntax: syntax)
            let followTarget = arrows.first { $0.sourceAddress == ins.address }?.targetAddress
            let hasBreakpoint = breakpointAddresses.contains(ins.address)
            let badge = DisassemblyRowText.branchBadge(for: ins.address, arrows: arrows)

            let trailing: DisassemblyTrailingText?
            if let comment = ins.comment, !comment.isEmpty {
                trailing = .comment("; " + comment)
            } else if let fn = ins.functionName, !fn.isEmpty {
                trailing = .symbol(DisassemblyRowText.symbol(function: fn, offset: ins.functionOffset))
            } else {
                trailing = nil
            }

            return DisassemblyInstructionRowViewModel(
                address: ins.address,
                addressText: ins.address.formattedHex(width: addressWidth, prefix: false),
                opcodes: ins.opcodes,
                mnemonic: ins.mnemonic,
                mnemonicStyle: MnemonicKind(ins.mnemonic),
                mnemonicTooltip: doc.map(DisassemblyTooltip.documentation),
                operands: ins.operandTokens.map(token),
                documentation: doc.map { DisassemblyDocumentationText(syntax: $0.syntax, summary: $0.summary) },
                branchBadge: badge.map { DisassemblyBranchBadge(text: $0.text, isTaken: $0.isTaken) },
                trailing: trailing,
                isActive: ins.address == activePC,
                isSelected: ins.address == selectedAddress,
                matchesHighlightedSourceLine: highlightedSourceLine != nil && ins.sourceLine == highlightedSourceLine,
                hasBreakpoint: hasBreakpoint,
                startsNewFunction: DisassemblyRowText.startsNewFunction(at: index, in: items),
                selectAction: .select(ins.address),
                breakpointAction: .toggleBreakpoint(ins.address),
                followAction: followTarget.map { .followAddress($0) },
                menu: menu(for: ins, hasBreakpoint: hasBreakpoint, followTarget: followTarget)
            )
        }

        private func token(_ text: String) -> DisassemblyOperandToken {
            let style = OperandTokenKind(text)
            let tooltip = style == .punctuation ? nil : registers.register(forToken: text).map {
                DisassemblyTooltip.register(token: text, register: $0, pointerWidthBytes: pointerWidthBytes)
            }
            return DisassemblyOperandToken(
                text: text,
                style: style,
                isHighlighted: highlightedToken == text.lowercased(),
                tooltip: tooltip,
                clickAction: style == .punctuation
                    ? nil
                    : .highlightToken(DisassemblyTokenHighlight.toggled(clicked: text, current: highlightedToken))
            )
        }

        private func menu(for ins: DisassemblyInstruction, hasBreakpoint: Bool, followTarget: Address?) -> [DisassemblyMenuEntry] {
            let addr = ins.address.shortHex
            var entries: [DisassemblyMenuEntry] = [
                .item(title: hasBreakpoint ? "Remove Breakpoint (\(addr))" : "Add Breakpoint (\(addr))",
                      action: .toggleBreakpoint(ins.address)),
                .item(title: "Run to Cursor", action: .runToAddress(ins.address))
            ]
            if canSetProgramCounter {
                entries.append(.item(title: "Set Program Counter Here", action: .setProgramCounter(ins.address)))
            }
            entries.append(.separator)
            if let followTarget {
                entries.append(.item(title: "Follow Target (\(followTarget.shortHex))", action: .followAddress(followTarget)))
            }
            entries.append(.item(title: "Inspect in Hex Dump (\(addr))", action: .followInHex(ins.address)))
            entries.append(.separator)
            entries.append(.item(title: "Copy Address", action: .copyToPasteboard(addr)))
            entries.append(.item(title: "Copy Instruction", action: .copyToPasteboard("\(addr)  \(ins.fullText)")))
            return entries
        }
    }
}

extension JumpArrowViewModel {
    init(arrow: BranchArrow, rowCount: Int, activePC: Address?, selectedAddress: Address?) {
        let isActive = arrow.sourceAddress == activePC || arrow.sourceAddress == selectedAddress
        let role: Role
        if arrow.kind == .call {
            role = .call
        } else if isActive && arrow.evaluation == .notTaken {
            role = .notTaken
        } else {
            role = arrow.isBackward ? .backward : .forward
        }
        self.init(
            id: arrow.id,
            sourceRow: arrow.sourceRow,
            endRow: arrow.targetRow ?? (arrow.isBackward ? 0 : max(0, rowCount - 1)),
            lane: arrow.lane,
            role: role,
            isActive: isActive,
            isDashed: !isActive && arrow.kind == .conditional,
            hasArrowhead: arrow.targetRow != nil,
            isOffListingStub: arrow.kind == .call && arrow.targetRow == nil,
            pointsUp: arrow.isBackward
        )
    }
}
