import SwiftUI
import Observation

/// A layout tab group: tab bar, divider, and the selected component.
public struct TabGroupView: View {
    let id: String
    let tabs: [WorkspaceComponent]
    @Bindable var store: DebugStore

    public init(id: String, tabs: [WorkspaceComponent], store: DebugStore) {
        self.id = id
        self.tabs = tabs
        self.store = store
    }

    public var body: some View {
        let shown = LayoutNode.availableTabs(tabs, capabilities: store.capabilities)
        if let active = LayoutNode.activeTab(of: shown, groupID: id, activeTabs: store.workspace.activeTabs) {
            VStack(spacing: 0) {
                ComponentTabBar(tabs: shown, active: active, debuggerName: store.debuggerName,
                                onSelect: { store.selectTab($0, inGroup: id) })

                Divider()

                ComponentHost(component: active, store: store)
            }
        }
    }
}
