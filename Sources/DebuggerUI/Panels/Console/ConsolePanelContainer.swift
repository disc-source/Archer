import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the console panel model from `DebugStore` and routes intents to the
/// console store.
public struct ConsolePanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        ConsolePanel(
            model: .make(lines: store.console.lines),
            onAction: { store.console.handle($0) }
        )
    }
}

extension ConsoleStore {
    /// Routes intents emitted by `ConsolePanel`.
    public func handle(_ action: ConsolePanelAction) {
        switch action {
        case .clear: clear(ConsolePanelModel.streams)
        }
    }
}
