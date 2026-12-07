import SwiftUI
import Observation
import DebuggerCore

/// The debugging workspace for one session: toolbar, perspectives and value inspector footer. The host shows it while the session is open and the connection screen otherwise.
public struct MainWindowView: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        VStack(spacing: 0) {
            WorkspaceLayout(store: store)
            Divider()
            ValueInspectorFooterContainer(store: store)
        }
        .toolbar {
            WorkspaceToolbar(model: store.toolbarModel, onAction: { store.handle($0) })
        }
        .frame(minWidth: 1100, minHeight: 720)
    }
}
