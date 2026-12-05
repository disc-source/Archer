import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the source pane model from `DebugStore` and routes intents back to it.
public struct SourcePaneContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        SourcePane(
            model: .make(
                activeFile: store.source.activeFile,
                activeLine: store.source.activeLine,
                pcFile: store.source.pcFile,
                activeLines: store.source.activeLines,
                missingPath: store.source.missingPath,
                openTabs: store.source.tabs,
                breakpoints: store.breakpoints.items,
                availableFiles: store.source.availableFiles
            ),
            onAction: { store.source.handle($0) },
            canvas: { SourceCanvasContainer(store: store) }
        )
    }
}

extension SourceStore {
    /// Routes intents emitted by `SourcePane`.
    public func handle(_ action: SourcePaneAction) {
        switch action {
        case .refreshFiles: Task { await refreshAvailableFiles() }
        case .openFile(let path): open(path: path)
        case .selectTab(let path): selectTab(path: path)
        case .closeTab(let path): closeTab(path: path)
        case .addSearchRoot(let path): addSearchRoot(path)
        }
    }
}
