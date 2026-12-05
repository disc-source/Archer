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
            model: .make(breakpoints: store.breakpoints),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `BreakpointsPanel`.
    public func handle(_ action: BreakpointsPanelAction) {
        switch action {
        case .add(let spec):
            addBreakpoint(spec)
        case .remove(let id):
            removeBreakpoint(id: id)
        case .setEnabled(let id, let enabled):
            setBreakpointEnabled(id: id, enabled: enabled)
        case .setCondition(let id, let condition):
            setBreakpointCondition(id: id, condition: condition)
        }
    }
}
