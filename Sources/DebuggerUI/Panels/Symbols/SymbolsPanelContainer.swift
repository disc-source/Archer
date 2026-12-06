import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
public struct SymbolsPanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        SymbolsPanel(
            model: .make(
                symbols: store.symbols.symbols,
                isStale: store.symbols.isStale,
                isLoading: store.symbols.isLoading,
                loadError: store.symbols.loadError
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `SymbolsPanel`.
    public func handle(_ action: SymbolsPanelAction) {
        switch action {
        case .disassemble(let name, let start, let size):
            showDisassembly(ofSymbol: name, start: start, size: size)
        case .showHex(let address, let count):
            followInHex(address, space: .virtual, count: count)
        case .openSource(let path, let line):
            showSource(path: path, line: line)
        case .toggleBreakpoint(let address):
            breakpoints.toggle(address: address)
        case .reload:
            reloadSymbolTable()
        }
    }
}
