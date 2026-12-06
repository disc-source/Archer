import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
public struct MemoryMapPanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        MemoryMapPanel(
            model: .make(regions: store.memory.regions),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `MemoryMapPanel`.
    public func handle(_ action: MemoryMapPanelAction) {
        switch action {
        case .showHex(let address, let count):
            followInHex(address, space: .virtual, count: count)
        case .disassembleSection(let section):
            showDisassembly(of: section)
        }
    }
}
