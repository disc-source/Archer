import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the disassembly pane model from `DebugStore` and routes intents back to it.
public struct DisassemblyPaneContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        DisassemblyPane(
            model: .make(
                pc: store.activePC,
                items: store.disassemblyItems,
                frames: store.stackFrames,
                includeRelated: store.includeRelatedDisassembly,
                architecture: store.architecture,
                syntax: store.disassemblySyntax,
                mode: store.disassemblyMode,
                visibleColumns: store.visibleDisassemblyColumns
            ),
            onAction: { store.handle($0) },
            canvas: { DisassemblyCanvasContainer(store: store) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `DisassemblyPane`.
    public func handle(_ action: DisassemblyPaneAction) {
        switch action {
        case .toggleRelated: toggleRelatedDisassembly()
        case .jumpTo(let address): followInDisassembly(address)
        case .setSyntax(let syntax): setDisassemblySyntax(syntax)
        case .setMode(let mode): setDisassemblyMode(mode)
        case .setColumn(let column, let visible): setDisassemblyColumn(column, visible: visible)
        case .showAllColumns: showAllDisassemblyColumns()
        case .resetColumns: resetDisassemblyColumns()
        }
    }
}
