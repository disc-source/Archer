import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the monitor panel model from `DebugStore` and routes intents to the console store.
public struct QemuMonitorPanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        QemuMonitorPanel(
            model: .make(lines: store.console.lines, capabilities: store.capabilities, status: store.status),
            onAction: { store.console.handle($0) }
        )
    }
}

extension ConsoleStore {
    /// Routes intents emitted by `QemuMonitorPanel`.
    public func handle(_ action: QemuMonitorPanelAction) {
        switch action {
        case .execute(let command): executeMonitor(command)
        case .clear: clear([.monitor])
        }
    }
}
