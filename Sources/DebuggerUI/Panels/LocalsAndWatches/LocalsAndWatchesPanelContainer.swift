import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
/// Owns the transient expression-evaluation result, since evaluation is a request/response
/// rather than store state.
public struct LocalsAndWatchesPanelContainer: View {
    @Bindable var store: DebugStore
    @State private var evaluation: EvaluationState = .idle

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        LocalsAndWatchesPanel(
            model: .make(
                locals: store.locals,
                watches: store.watches,
                changedNames: store.changedVariableNames,
                isPaused: store.status.isPaused,
                evaluation: evaluation
            ),
            onAction: handle
        )
    }

    private func handle(_ action: LocalsAndWatchesPanelAction) {
        switch action {
        case .evaluate(let expression):
            let expr = expression.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !expr.isEmpty else { return }
            evaluation.failed = false
            Task {
                let res = await store.evaluateHover(expression: expr)
                evaluation = EvaluationState(result: res, failed: res == nil)
            }
        default:
            store.handle(action)
        }
    }
}

extension DebugStore {
    /// Routes store-backed intents emitted by `LocalsAndWatchesPanel`.
    /// `.evaluate` is request/response and is handled by `LocalsAndWatchesPanelContainer`.
    public func handle(_ action: LocalsAndWatchesPanelAction) {
        switch action {
        case .expand(let id):
            expandVariable(id: id)
        case .addWatch(let expression):
            addWatch(expression: expression)
        case .removeWatch(let id):
            removeWatch(id: id)
        case .evaluate:
            break
        }
    }
}
