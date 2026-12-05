import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
public struct StackViewPanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        StackViewPanel(
            model: .make(
                chunk: store.memory.stackChunk,
                stackPointer: store.memory.stackPointerAddress,
                architecture: store.architecture
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `StackViewPanel`.
    public func handle(_ action: StackViewPanelAction) {
        switch action {
        case .followInHex(let address):
            followInHex(address)
        }
    }
}
