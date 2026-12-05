import SwiftUI
import Observation

/// Tabbed bottom drawer: Hex / Stack / Console / Breakpoints / Memory Map.
public struct BottomDrawer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            BottomDrawerTabBar(active: store.activeBottomTab, onSelect: { store.activeBottomTab = $0 })

            Divider()

            switch store.activeBottomTab {
            case .hex:
                HexPaneContainer(store: store)
            case .stack:
                StackViewPanelContainer(store: store)
            case .console:
                ConsolePanelContainer(store: store)
            case .breakpoints:
                BreakpointsPanelContainer(store: store)
            case .memoryMap:
                MemoryMapPanelContainer(store: store)
            }
        }
    }
}
