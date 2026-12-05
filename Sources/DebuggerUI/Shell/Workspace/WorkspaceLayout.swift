import SwiftUI
import Observation

/// Split-view arrangement of panes and panels for each workspace perspective.
public struct WorkspaceLayout: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        switch store.perspective {
        case .sourceFirst:
            VSplitView {
                HSplitView {
                    SourcePaneContainer(store: store)
                        .frame(minWidth: 520)
                    VSplitView {
                        LocalsAndWatchesPanelContainer(store: store)
                        CallStackAndCoresPanelContainer(store: store)
                    }
                    .frame(minWidth: 280, idealWidth: 340, maxWidth: 460)
                }
                BottomDrawer(store: store)
                    .frame(minHeight: 180, idealHeight: 230)
            }

        case .hybrid:
            VSplitView {
                HSplitView {
                    SourcePaneContainer(store: store)
                        .frame(minWidth: 340)
                    DisassemblyPaneContainer(store: store)
                        .frame(minWidth: 400)
                    VSplitView {
                        RegistersPanelContainer(store: store)
                        LocalsAndWatchesPanelContainer(store: store)
                    }
                    .frame(minWidth: 280, idealWidth: 340, maxWidth: 460)
                }
                BottomDrawer(store: store)
                    .frame(minHeight: 180, idealHeight: 230)
            }

        case .reversing:
            VSplitView {
                HSplitView {
                    DisassemblyPaneContainer(store: store)
                        .frame(minWidth: 520)
                    RegistersPanelContainer(store: store)
                        .frame(minWidth: 320, idealWidth: 380)
                }
                HSplitView {
                    HexPaneContainer(store: store)
                        .frame(minWidth: 480)
                    VSplitView {
                        StackViewPanelContainer(store: store)
                        CallStackAndCoresPanelContainer(store: store)
                    }
                    .frame(minWidth: 320, idealWidth: 380)
                }
                .frame(minHeight: 220, idealHeight: 280)
            }
        }
    }
}
