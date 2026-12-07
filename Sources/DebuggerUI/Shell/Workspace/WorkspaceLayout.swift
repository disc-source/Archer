import SwiftUI
import Observation

/// The current perspective's layout, built from its `LayoutNode` tree.
public struct WorkspaceLayout: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        if let perspective = store.currentPerspective {
            LayoutNodeView(node: perspective.layout, store: store)
                // Fresh views per perspective, as when each layout was its own switch branch.
                .id(perspective.id)
        }
    }
}

/// Renders one layout node, recursing into splits.
struct LayoutNodeView: View {
    let node: LayoutNode
    @Bindable var store: DebugStore

    var body: some View {
        switch node {
        case .component(let component, let size):
            ComponentHost(component: component, store: store)
                .sized(size)
        case .split(.horizontal, let children, let size):
            HSplitView { childViews(children) }
                .sized(size)
        case .split(.vertical, let children, let size):
            VSplitView { childViews(children) }
                .sized(size)
        case .tabs(let id, let components, let size):
            TabGroupView(id: id, tabs: components, store: store)
                .sized(size)
        }
    }

    private func childViews(_ children: [LayoutNode]) -> some View {
        ForEach(children.indices, id: \.self) { index in
            LayoutNodeView(node: children[index], store: store)
        }
    }
}

/// The one place a `WorkspaceComponent` becomes its store-bound container.
public struct ComponentHost: View {
    let component: WorkspaceComponent
    @Bindable var store: DebugStore

    public init(component: WorkspaceComponent, store: DebugStore) {
        self.component = component
        self.store = store
    }

    public var body: some View {
        switch component {
        case .source: SourcePaneContainer(store: store)
        case .disassembly: DisassemblyPaneContainer(store: store)
        case .hex: HexPaneContainer(store: store)
        case .registers: RegistersPanelContainer(store: store)
        case .localsAndWatches: LocalsAndWatchesPanelContainer(store: store)
        case .callStack: CallStackAndCoresPanelContainer(store: store)
        case .stack: StackViewPanelContainer(store: store)
        case .console: ConsolePanelContainer(store: store)
        case .debugger: DebuggerPanelContainer(store: store)
        case .qemuMonitor: QemuMonitorPanelContainer(store: store)
        case .wireLog: WireLogPanelContainer(store: store)
        case .breakpoints: BreakpointsPanelContainer(store: store)
        case .memoryMap: MemoryMapPanelContainer(store: store)
        case .symbols: SymbolsPanelContainer(store: store)
        }
    }
}

private extension View {
    @ViewBuilder
    func sized(_ hints: SizeHints) -> some View {
        if hints.isFlexible {
            self
        } else {
            frame(
                minWidth: hints.minWidth, idealWidth: hints.idealWidth, maxWidth: hints.maxWidth,
                minHeight: hints.minHeight, idealHeight: hints.idealHeight, maxHeight: hints.maxHeight
            )
        }
    }
}
