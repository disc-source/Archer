import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the wire log panel model from `DebugStore` and routes intents to the
/// console store. Owns the pretty-print toggle, since it shapes the derived rows.
public struct WireLogPanelContainer: View {
    @Bindable var store: DebugStore
    @State private var prettyPrint: Bool = true

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        WireLogPanel(
            model: .make(lines: store.console.wireLines, capabilities: store.capabilities, prettyPrint: prettyPrint),
            prettyPrint: $prettyPrint,
            onAction: { store.console.handle($0) }
        )
    }
}

extension ConsoleStore {
    /// Routes intents emitted by `WireLogPanel`.
    public func handle(_ action: WireLogPanelAction) {
        switch action {
        case .clear: clear([.wire])
        }
    }
}
