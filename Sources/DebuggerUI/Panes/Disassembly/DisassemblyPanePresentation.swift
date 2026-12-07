import DebuggerCore

// MARK: - View models

/// Everything the disassembly pane renders: its header and its canvas.
public struct DisassemblyPaneViewModel: Equatable, Sendable {
    public let header: DisassemblyHeaderViewModel
    public let canvas: DisassemblyViewModel

    public init(header: DisassemblyHeaderViewModel, canvas: DisassemblyViewModel) {
        self.header = header
        self.canvas = canvas
    }
}

/// The pane header, already decided: badges, button help, picker options and column rows.
public struct DisassemblyHeaderViewModel: Equatable, Sendable {
    /// Function badge text; nil hides the badge.
    public let functionName: String?
    /// Section badge when a whole section is listed; nil otherwise.
    public let section: SectionBadge?
    /// The Context button is on.
    public let includeRelated: Bool
    /// The "jump to PC" button; nil hides it.
    public let jumpToPC: ActionButton?
    /// Intel / AT&T picker; nil hides it.
    public let syntaxPicker: Choice?
    public let modePicker: Choice
    /// Rows of the Columns popover.
    public let columnItems: [DisassemblyColumnMenuItem]

    public struct SectionBadge: Equatable, Sendable {
        public let name: String
        public let rangeText: String
        public let help: String
    }

    public struct ActionButton: Equatable, Sendable {
        public let help: String
        public let action: DisassemblyPaneAction
    }

    /// A segmented picker: options in order, one selected.
    public struct Choice: Equatable, Sendable {
        public struct Option: Identifiable, Equatable, Sendable {
            public let id: String
            public let title: String
            public let action: DisassemblyPaneAction
        }

        public let options: [Option]
        public let selectedID: String

        public func action(for id: String) -> DisassemblyPaneAction? {
            options.first { $0.id == id }?.action
        }
    }
}

/// User intents emitted by the disassembly pane: its header, and its canvas wrapped in `.canvas`.
public enum DisassemblyPaneAction: Hashable, Sendable {
    case toggleRelated
    /// Leave the section listing for the usual window around the selection / PC.
    case closeSection
    case jumpTo(Address)
    case setSyntax(DisassemblySyntax)
    case setMode(DisassemblyMode)
    case setColumn(DisassemblyColumn, visible: Bool)
    case showAllColumns
    case resetColumns
    case canvas(DisassemblyAction)
}

// MARK: - Building from models

extension DisassemblyPaneViewModel {
    /// The one place disassembly models become the pane's view model. Pure.
    public static func make(
        items: [DisassemblyItem],
        branchArrows: [BranchArrow],
        frames: [StackFrame],
        section: DisassemblySection?,
        includeRelated: Bool,
        activePC: Address?,
        selectedAddress: Address?,
        highlightedSourceLine: Int?,
        highlightedToken: String?,
        breakpoints: [Breakpoint],
        registers: [RegisterValue],
        visibleColumns: Set<DisassemblyColumn>,
        architecture: TargetArchitecture,
        syntax: DisassemblySyntax,
        mode: DisassemblyMode,
        capabilities: BackendCapabilities
    ) -> DisassemblyPaneViewModel {
        DisassemblyPaneViewModel(
            header: .make(
                pc: activePC, items: items, frames: frames, section: section, includeRelated: includeRelated,
                architecture: architecture, syntax: syntax, mode: mode, visibleColumns: visibleColumns),
            canvas: .make(
                items: items, branchArrows: branchArrows, activePC: activePC, selectedAddress: selectedAddress,
                highlightedSourceLine: highlightedSourceLine, highlightedToken: highlightedToken,
                breakpoints: breakpoints, registers: registers, visibleColumns: visibleColumns,
                architecture: architecture, syntax: syntax, capabilities: capabilities)
        )
    }
}

extension DisassemblyHeaderViewModel {
    public static func make(
        pc: Address?,
        items: [DisassemblyItem],
        frames: [StackFrame],
        section: DisassemblySection? = nil,
        includeRelated: Bool,
        architecture: TargetArchitecture,
        syntax: DisassemblySyntax,
        mode: DisassemblyMode,
        visibleColumns: Set<DisassemblyColumn>
    ) -> DisassemblyHeaderViewModel {
        DisassemblyHeaderViewModel(
            functionName: activeFunctionName(pc: pc, items: items, frames: frames),
            section: section.map {
                let name = $0.name.isEmpty ? "Section" : $0.name
                return SectionBadge(name: name, rangeText: $0.rangeText,
                                    help: "Disassembling all of \(name) (\($0.rangeText))")
            },
            includeRelated: includeRelated,
            jumpToPC: pc.map { ActionButton(help: "Jump back to active Program Counter (\($0.shortHex))", action: .jumpTo($0)) },
            syntaxPicker: showsSyntaxPicker(for: architecture)
                ? Choice(
                    options: DisassemblySyntax.allCases.map { .init(id: $0.rawValue, title: $0.displayName, action: .setSyntax($0)) },
                    selectedID: syntax.rawValue)
                : nil,
            modePicker: Choice(
                options: DisassemblyMode.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, action: .setMode($0)) },
                selectedID: mode.rawValue),
            columnItems: DisassemblyColumnMenuItem.items(visibleColumns: visibleColumns)
        )
    }

    /// Function of the instruction at the PC, else the innermost frame's function.
    /// Returns nil for empty or unknown ("??") names.
    public static func activeFunctionName(pc: Address?, items: [DisassemblyItem], frames: [StackFrame]) -> String? {
        let atPC = pc.flatMap { DisassemblyItemQueries.instruction(at: $0, in: items)?.functionName }
        let resolved = (atPC?.isEmpty == false ? atPC : nil) ?? frames.first?.functionName
        guard let resolved, !resolved.isEmpty, resolved != "??" else { return nil }
        return resolved
    }

    /// Intel / AT&T only applies to x86 targets.
    public static func showsSyntaxPicker(for architecture: TargetArchitecture) -> Bool {
        architecture == .x86_64 || architecture == .x86_32 || architecture == .x86_16
    }
}
