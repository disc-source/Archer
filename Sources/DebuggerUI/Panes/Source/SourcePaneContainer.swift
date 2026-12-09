import SwiftUI
import AppKit
import Observation
import DebuggerCore

/// Store adapter: builds the source pane's model (chrome and canvas) from `DebugStore` and routes
/// its intents back. Hover evaluation is request/response, so it is passed through as an async closure.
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
                availableFiles: store.source.availableFiles,
                highlightedLine: store.source.highlightedLine,
                disassembly: store.disassembly.items,
                locals: store.variables.locals,
                isPaused: store.status.isPaused,
                activePC: store.activePC,
                frameIndex: store.selectedFrameIndex,
                threadID: store.currentThreadID,
                frameLocation: store.selectedFrameLocation,
                canLoadSymbols: store.capabilities.contains(.debugSymbolLoading)
            ),
            onAction: { store.handle($0) },
            evaluateHover: { expr in
                await store.variables.evaluateHover(expression: expr).map(SourceHoverCardViewModel.init)
            }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `SourcePane`.
    public func handle(_ action: SourcePaneAction) {
        switch action {
        case .refreshFiles: Task { await source.refreshAvailableFiles() }
        case .openFile(let path): source.open(path: path)
        case .selectTab(let path): source.selectTab(path: path)
        case .closeTab(let path): source.closeTab(path: path)
        case .addSearchRoot(let path): source.addSearchRoot(path)
        case .loadDebugSymbols(let path): loadSymbols(path: path, textOffset: nil)
        case .showLowLevel: selectPerspective(PerspectiveRegistry.lowLevel.id)
        case .canvas(let canvasAction): handle(canvasAction)
        }
    }

    /// Routes intents emitted by `SourceCanvasView`.
    public func handle(_ action: SourceCanvasAction) {
        switch action {
        case .toggleBreakpoint(let line):
            if let file = source.activeFile {
                breakpoints.toggle(file: file, line: line)
            }
        case .selectLine(let line):
            selectSourceLine(line)
        case .addWatch(let expression):
            variables.addWatch(expression: expression)
        case .copyToPasteboard(let text):
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}
