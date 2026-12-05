import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the hex grid model from `DebugStore` and routes intents back to it.
public struct HexGridContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        HexGridView(
            model: .make(chunk: store.hexChunk, changedOffsets: store.changedHexOffsets, architecture: store.architecture),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `HexGridView`.
    public func handle(_ action: HexGridAction) {
        switch action {
        case .inspect(let bytes, let label):
            selectedInspectorBytes = bytes
            selectedInspectorLabel = label
        }
    }
}
