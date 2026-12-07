import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the footer model from `DebugStore` and routes intents back to it.
public struct ValueInspectorFooterContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        ValueInspectorFooter(
            model: .make(
                inspected: store.memory.inspected,
                snapshot: store.memory.inspectorBytes,
                width: store.memory.inspectorWidth,
                registers: store.registers.values,
                hexChunk: store.memory.hexChunk,
                stackChunk: store.memory.stackChunk,
                sources: store.inspectorSourcesKeptCurrent,
                activePC: store.activePC,
                highlightedToken: store.disassembly.highlightedToken,
                architecture: store.architecture
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `ValueInspectorFooter`.
    public func handle(_ action: ValueInspectorFooterAction) {
        switch action {
        case .clearHighlight: disassembly.highlight(token: nil)
        case .clearValue: memory.clearInspection()
        case .setWidth(let width): memory.setInspectorWidth(width)
        }
    }
}
