import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
public struct BreakpointsPanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        BreakpointsPanel(
            model: .make(breakpoints: store.breakpoints.items),
            onAction: { store.breakpoints.handle($0) }
        )
    }
}

extension BreakpointsStore {
    /// Routes intents emitted by `BreakpointsPanel`.
    public func handle(_ action: BreakpointsPanelAction) {
        switch action {
        case .add(let spec): add(spec)
        case .remove(let id): remove(id: id)
        case .setEnabled(let id, let enabled): setEnabled(id: id, enabled: enabled)
        case .setCondition(let id, let condition): setCondition(id: id, condition: condition)
        }
    }
}
