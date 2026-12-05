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
                items: store.disassemblyItems,
                branchArrows: store.branchArrows,
                activePC: store.activePC,
                selectedAddress: store.selectedDisasmAddress,
                highlightedSourceLine: store.highlightedSourceLine,
                highlightedToken: store.highlightedToken,
                breakpoints: store.breakpoints,
                registers: store.registers,
                visibleColumns: store.visibleDisassemblyColumns,
                architecture: store.architecture,
                syntax: store.disassemblySyntax,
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
        case .selectInstruction(let ins):
            selectDisassemblyInstruction(ins)
        case .toggleBreakpoint(let address):
            toggleAddressBreakpoint(address: address)
        case .highlightToken(let token):
            highlightedToken = token
        case .followAddress(let address):
            followInDisassembly(address)
        case .runToAddress(let address):
            runToAddress(address)
        case .setProgramCounter(let address):
            setProgramCounter(address)
        case .followInHex(let address):
            followInHex(address)
        case .toggleColumn(let column):
            toggleDisassemblyColumn(column)
        case .resetColumns:
            resetDisassemblyColumns()
        }
    }
}
