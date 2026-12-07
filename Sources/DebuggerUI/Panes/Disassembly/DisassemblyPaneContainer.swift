import SwiftUI
import AppKit
import Observation
import DebuggerCore

/// Store adapter: builds the disassembly pane's view model from `DebugStore` and routes its
/// intents (header and canvas) back to it.
public struct DisassemblyPaneContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        DisassemblyPane(
            model: .make(
                items: store.disassembly.items,
                branchArrows: store.disassembly.branchArrows,
                frames: store.stackFrames,
                section: store.disassembly.section,
                includeRelated: store.disassembly.includeRelated,
                activePC: store.activePC,
                selectedAddress: store.disassembly.selectedAddress,
                highlightedSourceLine: store.source.highlightedLine,
                highlightedToken: store.disassembly.highlightedToken,
                breakpoints: store.breakpoints.items,
                registers: store.registers.values,
                visibleColumns: store.disassembly.visibleColumns,
                architecture: store.architecture,
                syntax: store.disassembly.syntax,
                mode: store.disassembly.mode,
                capabilities: store.capabilities
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `DisassemblyPane` and the Disassembly menu.
    public func handle(_ action: DisassemblyPaneAction) {
        switch action {
        case .toggleRelated: disassembly.toggleRelated()
        case .closeSection: disassembly.requestRefresh(around: disassembly.focusAddress)
        case .jumpTo(let address): followInDisassembly(address)
        case .setSyntax(let syntax): disassembly.setSyntax(syntax)
        case .setMode(let mode): disassembly.setMode(mode)
        case .setColumn(let column, let visible): disassembly.setColumn(column, visible: visible)
        case .showAllColumns: disassembly.showAllColumns()
        case .resetColumns: disassembly.resetColumns()
        case .canvas(let canvasAction): handle(canvasAction)
        }
    }

    /// Routes intents emitted by `DisassemblyCanvasView`.
    public func handle(_ action: DisassemblyAction) {
        switch action {
        case .select(let address): selectDisassemblyInstruction(at: address)
        case .toggleBreakpoint(let address): breakpoints.toggle(address: address)
        case .highlightToken(let token): disassembly.highlight(token: token)
        case .followAddress(let address): followInDisassembly(address)
        case .runToAddress(let address): runToAddress(address)
        case .setProgramCounter(let address): setProgramCounter(address)
        case .followInHex(let address): followInHex(address)
        case .copyToPasteboard(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case .toggleColumn(let column): disassembly.toggleColumn(column)
        case .resetColumns: disassembly.resetColumns()
        }
    }
}
