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
                activeFile: store.activeSourceFile,
                activeLine: store.activeSourceLine,
                pcFile: store.pcSourceFile,
                activeLines: store.activeSourceLines,
                missingPath: store.activeSourceMissingPath,
                openTabs: store.openSourceTabs,
                breakpoints: store.breakpoints,
                availableFiles: store.availableSourceFiles
            ),
            onAction: { store.handle($0) },
            canvas: { SourceCanvasContainer(store: store) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `SourcePane`.
    public func handle(_ action: SourcePaneAction) {
        switch action {
        case .refreshFiles: Task { await refreshAvailableSourceFiles() }
        case .openFile(let path): openSourceFile(path: path)
        case .selectTab(let path): selectSourceTab(path: path)
        case .closeTab(let path): closeSourceTab(path: path)
        case .addSearchRoot(let path): addSourceSearchRoot(path)
        }
    }
}
