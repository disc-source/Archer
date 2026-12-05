import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the canvas model from `DebugStore` and routes intents back to it.
/// Hover evaluation is request/response, so it is passed through as an async closure.
public struct SourceCanvasContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        SourceCanvasView(
            model: .make(
                activeFile: store.activeSourceFile,
                pcFile: store.pcSourceFile,
                lines: store.activeSourceLines,
                pcLine: store.activeSourceLine,
                highlightedLine: store.highlightedSourceLine,
                breakpoints: store.breakpoints,
                disassembly: store.disassemblyItems,
                locals: store.locals,
                isPaused: store.status.isPaused,
                activePC: store.activePC,
                frameIndex: store.selectedFrameIndex,
                threadID: store.currentThreadID
            ),
            onAction: { store.handle($0) },
            evaluateHover: { expr in await store.evaluateHover(expression: expr) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `SourceCanvasView`.
    public func handle(_ action: SourceCanvasAction) {
        switch action {
        case .toggleBreakpoint(let line):
            if let file = activeSourceFile {
                toggleSourceBreakpoint(file: file, line: line)
            }
        case .selectLine(let line):
            selectSourceLine(line)
        case .addWatch(let expression):
            addWatch(expression: expression)
        }
    }
}
