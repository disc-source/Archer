import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the debugger panel model from `DebugStore` and routes intents back
/// to it. Owns the stream filter and pretty-print toggle, since they shape the derived rows.
public struct DebuggerPanelContainer: View {
    @Bindable var store: DebugStore
    @State private var filter: DebuggerStreamFilter = .all
    @State private var prettyPrint: Bool = true

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        DebuggerPanel(
            model: .make(
                lines: store.console.lines,
                filter: filter,
                prettyPrint: prettyPrint,
                debuggerName: store.debuggerName
            ),
            filter: $filter,
            prettyPrint: $prettyPrint,
            onAction: { store.console.handle($0) }
        )
    }
}

extension ConsoleStore {
    /// Routes intents emitted by `DebuggerPanel`.
    public func handle(_ action: DebuggerPanelAction) {
        switch action {
        case .execute(let command): execute(command)
        case .clear: clear(DebuggerPanelModel.streams)
        }
    }
}
