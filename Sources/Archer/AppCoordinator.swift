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

    /// The perspectives a session can open in. Automatic keeps the usual one when the target
    /// has source-level debug info and opens Low-Level when it has none.
    var startPerspectives: StartPerspectiveOptions {
        let usual = perspectives.initialSelection.perspectiveID
        let lowLevel = perspectives.all.contains { $0.id == PerspectiveRegistry.lowLevel.id } ? PerspectiveRegistry.lowLevel.id : usual
        return StartPerspectiveOptions(
            options: perspectives.choices.map { .init(id: $0.id, title: $0.title) },
            withSourceID: usual,
            withoutSourceID: lowLevel
        )
    }

    /// Starts a session with `config`, replacing any session that hasn't opened (e.g. a failed connect).
    func start(_ config: TargetConnectionConfig) {
        let previous = session
        let store = DebugStore(registry: registry, config: config, perspectives: perspectives)
        // Chosen before connecting, so the workspace opens in it rather than switching after.
        store.selectPerspective(startPerspectives.resolve(
            setting: config[TargetConnectionConfig.startPerspectiveKey]?.string,
            hasSource: connection.assessment(for: config)?.hasSource
        ))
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
