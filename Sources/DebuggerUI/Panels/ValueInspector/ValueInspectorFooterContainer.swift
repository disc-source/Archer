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
                selectedBytes: store.memory.inspectorBytes,
                selectedLabel: store.memory.inspectorLabel,
                activePC: store.activePC,
                highlightedToken: store.disassembly.highlightedToken,
                architecture: store.architecture
            ),
            onAction: { store.disassembly.handle($0) }
        )
    }
}

extension DisassemblyStore {
    /// Routes intents emitted by `ValueInspectorFooter`.
    public func handle(_ action: ValueInspectorFooterAction) {
        switch action {
        case .clearHighlight: highlight(token: nil)
        }
    }
}
