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
                selectedBytes: store.selectedInspectorBytes,
                selectedLabel: store.selectedInspectorLabel,
                activePC: store.activePC,
                highlightedToken: store.highlightedToken,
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
        case .clearHighlight:
            highlightedToken = nil
        }
    }
}
