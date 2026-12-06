import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the hex pane model from `DebugStore` and routes intents back to it.
public struct HexPaneContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        HexPane(
            model: .make(
                baseAddress: store.memory.hexBaseAddress,
                byteCount: store.memory.hexByteCount,
                memorySpace: store.memory.hexMemorySpace,
                capabilities: store.capabilities,
                isPaused: store.status.isPaused,
                inspectorLabel: store.memory.inspectorLabel,
                searchQuery: store.memory.hexSearch,
                searchMatchCount: store.memory.hexSearchMatches.count,
                searchIndex: store.memory.hexSearchIndex,
                hasMemory: store.memory.hexChunk != nil
            ),
            onAction: { store.handle($0) },
            grid: { HexGridContainer(store: store) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `HexPane`.
    public func handle(_ action: HexPaneAction) {
        switch action {
        case .navigate(.address(let address)): followInHex(address)
        case .navigate(.expression(let expression)): memory.lockHex(expression: expression)
        case .setMemorySpace(let space): memory.setHexSpace(space)
        case .writeMemory(let address, let bytes): memory.write(address: address, bytes: bytes)
        case .search(let query): memory.setHexSearch(query)
        case .nextMatch: memory.nextHexMatch()
        case .previousMatch: memory.previousHexMatch()
        }
    }
}
