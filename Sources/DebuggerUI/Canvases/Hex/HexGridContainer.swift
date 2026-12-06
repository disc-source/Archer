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
            model: .make(
                chunk: store.memory.hexChunk,
                changedOffsets: store.memory.changedHexOffsets,
                architecture: store.architecture,
                searchMatches: store.memory.hexSearchMatches,
                searchLength: store.memory.hexSearchLength,
                currentMatchOffset: store.memory.currentHexMatchOffset
            ),
            onAction: { store.memory.handle($0) }
        )
    }
}

extension MemoryStore {
    /// Routes intents emitted by `HexGridView`.
    public func handle(_ action: HexGridAction) {
        switch action {
        case .inspect(let bytes, let label): inspect(bytes: bytes, label: label)
        }
    }
}
