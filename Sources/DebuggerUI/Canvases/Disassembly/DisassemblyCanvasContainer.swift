import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the canvas model from `DebugStore` and routes intents back to it.
public struct DisassemblyCanvasContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        DisassemblyCanvasView(
            model: .make(
                items: store.disassembly.items,
                branchArrows: store.disassembly.branchArrows,
                activePC: store.activePC,
                selectedAddress: store.disassembly.selectedAddress,
                highlightedSourceLine: store.source.highlightedLine,
                highlightedToken: store.disassembly.highlightedToken,
                breakpoints: store.breakpoints.items,
                registers: store.registers.values,
                visibleColumns: store.disassembly.visibleColumns,
                architecture: store.architecture,
                syntax: store.disassembly.syntax,
                capabilities: store.capabilities
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `DisassemblyCanvasView`.
    public func handle(_ action: DisassemblyCanvasAction) {
        switch action {
        case .selectInstruction(let ins): selectDisassemblyInstruction(ins)
        case .toggleBreakpoint(let address): breakpoints.toggle(address: address)
        case .highlightToken(let token): disassembly.highlight(token: token)
        case .followAddress(let address): followInDisassembly(address)
        case .runToAddress(let address): runToAddress(address)
        case .setProgramCounter(let address): setProgramCounter(address)
        case .followInHex(let address): followInHex(address)
        case .toggleColumn(let column): disassembly.toggleColumn(column)
        case .resetColumns: disassembly.resetColumns()
        }
    }
}
