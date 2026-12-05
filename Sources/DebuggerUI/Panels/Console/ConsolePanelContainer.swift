import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
/// Owns the stream filter and pretty-print toggle, since they shape the derived rows.
public struct ConsolePanelContainer: View {
    @Bindable var store: DebugStore
    @State private var filter: ConsoleStreamFilter = .all
    @State private var prettyPrint: Bool = true

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        ConsolePanel(
            model: .make(
                lines: store.consoleLines,
                filter: filter,
                prettyPrint: prettyPrint,
                supportsMonitor: store.capabilities.contains(.monitorCommands)
            ),
            filter: $filter,
            prettyPrint: $prettyPrint,
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `ConsolePanel`.
    public func handle(_ action: ConsolePanelAction) {
        switch action {
        case .execute(let command, .debugger):
            executeConsole(command)
        case .execute(let command, .monitor):
            executeMonitor(command)
        case .clear:
            consoleLines.removeAll()
        }
    }
}
