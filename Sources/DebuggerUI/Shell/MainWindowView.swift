import SwiftUI
import Observation
import DebuggerCore

/// Root window: startup/connection page or the debugging workspace, plus toolbar,
/// value inspector footer, connection sheet, and command palette.
public struct MainWindowView: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        ZStack {
            if store.status.isConnected {
                VStack(spacing: 0) {
                    WorkspaceLayout(store: store)
                    Divider()
                    ValueInspectorFooterContainer(store: store)
                }
            } else {
                StartupConnectionContainer(store: store)
            }

            if store.isCommandPalettePresented {
                CommandPaletteContainer(store: store)
            }
        }
        .toolbar {
            WorkspaceToolbar(model: store.toolbarModel, onAction: { store.handle($0) })
        }
        .sheet(isPresented: $store.isConnectionSheetPresented) {
            ConnectionSheetContainer(store: store)
        }
        .frame(minWidth: 1100, minHeight: 720)
    }
}
