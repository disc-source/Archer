import SwiftUI
import Observation
import DebuggerCore

/// Store adapter for the connection screen. Owns the draft config, seeded from the store on appear.
///
/// The connection UI keeps its own state in `ConnectionStore`; the only thing it hands out is the
/// config the user connects with (`onConnect`). The host starts the debug session and reports that
/// session's `status` back, so the screen can show "Connecting…" and a failed attempt.
public struct StartupConnectionContainer: View {
    let store: ConnectionStore
    let status: SessionStatus
    let onConnect: (TargetConnectionConfig) -> Void
    @State private var config = TargetConnectionConfig()

    public init(store: ConnectionStore, status: SessionStatus, onConnect: @escaping (TargetConnectionConfig) -> Void) {
        self.store = store
        self.status = status
        self.onConnect = onConnect
    }

    public var body: some View {
        StartupConnectionView(
            form: store.form(for: config, status: status),
            controls: ConnectionControlsModel(status: status, isTesting: store.isTesting),
            config: $config,
            onAction: { store.handle($0, draft: $config, onConnect: onConnect) }
        )
        .onAppear {
            config = store.config
            store.clearDetailsResult()
        }
        .onChange(of: config.backendID) { store.clearDetailsResult() }
    }
}

extension ConnectionStore {
    /// The connection form for the draft `config`.
    func form(for config: TargetConnectionConfig, status: SessionStatus) -> ConnectionFormModel {
        .make(
            descriptors: registry.allDescriptors(),
            config: config,
            testResult: lastTestResult,
            details: ConnectionDetailsModel(status: status, isFetching: isFetchingDetails, result: lastDetailsResult)
        )
    }

    /// Routes a form intent. A details fetch writes what it finds into `draft`; connecting saves
    /// the config as the one to offer next time and hands it to `onConnect`.
    func handle(_ action: ConnectionAction, draft: Binding<TargetConnectionConfig>,
                onConnect: (TargetConnectionConfig) -> Void) {
        switch action {
        case .test(let config):
            Task { await test(config) }
        case .fetchDetails(let config):
            Task {
                let updates = await fetchDetails(config)
                draft.wrappedValue = ConnectionConfigEditor.applying(updates, to: draft.wrappedValue)
            }
        case .connect(let config):
            save(config)
            clearTestResult()
            onConnect(config)
        case .clearTestResult:
            clearTestResult()
        }
    }
}
