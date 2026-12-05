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
                activeFile: store.source.activeFile,
                pcFile: store.source.pcFile,
                lines: store.source.activeLines,
                pcLine: store.source.activeLine,
                highlightedLine: store.source.highlightedLine,
                breakpoints: store.breakpoints.items,
                disassembly: store.disassembly.items,
                locals: store.variables.locals,
                isPaused: store.status.isPaused,
                activePC: store.activePC,
                frameIndex: store.selectedFrameIndex,
                threadID: store.currentThreadID
            ),
            onAction: { store.handle($0) },
            evaluateHover: { expr in await store.variables.evaluateHover(expression: expr) }
        )
    }
}

extension DebugStore {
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
        }
    }
}
