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
                items: store.disassembly.items,
                frames: store.stackFrames,
                section: store.disassembly.section,
                includeRelated: store.disassembly.includeRelated,
                architecture: store.architecture,
                syntax: store.disassembly.syntax,
                mode: store.disassembly.mode,
                visibleColumns: store.disassembly.visibleColumns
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
        case .toggleRelated: disassembly.toggleRelated()
        case .closeSection: disassembly.requestRefresh(around: disassembly.focusAddress)
        case .jumpTo(let address): followInDisassembly(address)
        case .setSyntax(let syntax): disassembly.setSyntax(syntax)
        case .setMode(let mode): disassembly.setMode(mode)
        case .setColumn(let column, let visible): disassembly.setColumn(column, visible: visible)
        case .showAllColumns: disassembly.showAllColumns()
        case .resetColumns: disassembly.resetColumns()
        }
    }
}
