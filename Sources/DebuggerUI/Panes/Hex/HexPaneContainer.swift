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
                baseAddress: store.hexBaseAddress,
                memorySpace: store.hexMemorySpace,
                capabilities: store.capabilities,
                isPaused: store.status.isPaused,
                inspectorLabel: store.selectedInspectorLabel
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
        case .navigate(.address(let address)):
            followInHex(address)
        case .navigate(.expression(let expression)):
            hexLockExpression = expression
            Task { await refreshHexMemory() }
        case .setMemorySpace(let space):
            hexMemorySpace = space
            Task { await refreshHexMemory() }
        case .writeMemory(let address, let bytes):
            writeMemory(address: address, bytes: bytes)
        }
    }
}
