import SwiftUI
import Observation
import DebuggerCore

/// Store adapter: derives the panel model from `DebugStore` and routes intents back to it.
public struct CallStackAndCoresPanelContainer: View {
    @Bindable var store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        CallStackAndCoresPanel(
            model: .make(
                threads: store.threads,
                frames: store.stackFrames,
                selectedFrameLevel: store.selectedFrameIndex
            ),
            onAction: { store.handle($0) }
        )
    }
}

extension DebugStore {
    /// Routes intents emitted by `CallStackAndCoresPanel`.
    public func handle(_ action: CallStackAndCoresPanelAction) {
        switch action {
        case .selectThread(let id):
            if let thread = threads.first(where: { $0.id == id }) {
                selectThread(thread)
            }
        case .selectFrame(let level):
            if let frame = stackFrames.first(where: { $0.level == level }) {
                selectFrame(frame)
            }
        }
    }
}
