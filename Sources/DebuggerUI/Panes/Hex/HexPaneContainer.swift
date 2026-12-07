import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: builds the hex pane's model (header, search and grid) from `DebugStore` and
/// routes its intents back to it.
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
                searchMatches: store.memory.hexSearchMatches,
                searchIndex: store.memory.hexSearchIndex,
                chunk: store.memory.hexChunk,
                changedOffsets: store.memory.changedHexOffsets,
                selectedOffset: store.memory.hexSelectedOffset,
                architecture: store.architecture
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `HexPane`.
    public func handle(_ action: HexPaneAction) {
        switch action {
        case .navigate(let input):
            switch HexNavigationTarget.parse(input) {
            case .address(let address): followInHex(address)
            case .expression(let expression): memory.lockHex(expression: expression)
            }
        case .setMemorySpace(let space): memory.setHexSpace(space)
        case .writeMemory(let draft):
            if let address = draft.parsedAddress, let bytes = draft.parsedBytes {
                memory.write(address: address, bytes: bytes)
            }
        case .search(let query): memory.setHexSearch(query)
        case .nextMatch: memory.nextHexMatch()
        case .previousMatch: memory.previousHexMatch()
        case .grid(.selectByte(let offset)): memory.selectHexByte(at: offset)
        }
    }
}
