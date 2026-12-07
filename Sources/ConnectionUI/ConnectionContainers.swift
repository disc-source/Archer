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
    let perspectives: StartPerspectiveOptions
    let onConnect: (TargetConnectionConfig) -> Void
    @State private var config = TargetConnectionConfig()

    public init(store: ConnectionStore, status: SessionStatus, perspectives: StartPerspectiveOptions = .none,
                onConnect: @escaping (TargetConnectionConfig) -> Void) {
        self.store = store
        self.status = status
        self.perspectives = perspectives
        self.onConnect = onConnect
    }

    public var body: some View {
        StartupConnectionView(
            form: store.form(for: config, status: status, perspectives: perspectives),
            controls: ConnectionControlsModel(status: status, isTesting: store.isTesting),
            config: $config,
            onAction: { store.handle($0, draft: $config, onConnect: onConnect) }
        )
        .onAppear {
            config = store.config
            store.clearDetailsResult()
        }
        .onChange(of: config.backendID) { store.clearDetailsResult() }
        // Re-read the target whenever the file, its dSYM, the slice or the backend changes.
        .task(id: store.inspectionRequest(for: config)) {
            await store.inspect(config)
        }
        .task {
            await store.refreshRecentStates()
        }
    }
}

extension ConnectionStore {
    /// The connection form for the draft `config`.
    func form(for config: TargetConnectionConfig, status: SessionStatus,
              perspectives: StartPerspectiveOptions = .none) -> ConnectionFormModel {
        let descriptors = registry.allDescriptors()
        return .make(
            descriptors: descriptors,
            config: config,
            testResult: lastTestResult,
            details: ConnectionDetailsModel(status: status, isFetching: isFetchingDetails, result: lastDetailsResult),
            inspection: inspection,
            perspectives: perspectives,
            recents: RecentTargetModel.make(recentTargets, states: recentStates, descriptors: descriptors, draft: config)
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
            recordRecent(config)
            clearTestResult()
            onConnect(config)
        case .clearTestResult:
            clearTestResult()
        case .switchBackend(let id):
            let descriptors = registry.allDescriptors()
            guard let target = descriptors.first(where: { $0.id == id }) else { return }
            draft.wrappedValue = ConnectionConfigEditor.switchingBackend(to: target, in: draft.wrappedValue,
                                                                         descriptors: descriptors)
        case .openFile(let path):
            let format = BinaryInspector.inspect(path: path)?.format
            draft.wrappedValue = ConnectionConfigEditor.openingFile(path, format: format, in: draft.wrappedValue,
                                                                    descriptors: registry.allDescriptors())
        case .openRecent(let id):
            guard let entry = recentTargets.first(where: { $0.id == id }) else { return }
            draft.wrappedValue = entry.config
        }
    }
}
