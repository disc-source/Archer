import Observation
import DebuggerCore
import ConnectionUI
import DebuggerUI

/// Connects the two halves of the app. The connection screen (`ConnectionStore`) picks a config;
/// each Connect builds a fresh `DebugStore` for that session, which is dropped when it closes so
/// the connection screen shows again.
@Observable
@MainActor
final class AppCoordinator {
    let registry: BackendRegistry
    let perspectives: PerspectiveRegistry
    let connection: ConnectionStore
    /// The session being started, open, or the one whose connect just failed.
    private(set) var session: DebugStore?

    init(registry: BackendRegistry, perspectives: PerspectiveRegistry, connection: ConnectionStore) {
        self.registry = registry
        self.perspectives = perspectives
        self.connection = connection
    }

    /// True while the debugger workspace shows; otherwise the connection screen does.
    var isSessionOpen: Bool { session?.status.isConnected ?? false }

    /// The status the connection screen shows: "Connecting…", a failed connect, or idle.
    var connectionScreenStatus: SessionStatus { session?.status ?? .disconnected }

    /// Starts a session with `config`, replacing any session that hasn't opened (e.g. a failed connect).
    func start(_ config: TargetConnectionConfig) {
        let previous = session
        let store = DebugStore(registry: registry, config: config, perspectives: perspectives)
        store.onClose = { [weak self, weak store] in
            guard let self, let store, self.session === store else { return }
            self.session = nil
        }
        session = store
        Task {
            await previous?.disconnect()
            await store.connect(config: config)
        }
    }
}
