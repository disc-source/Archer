import SwiftUI
import Observation
import DebuggerCore

/// Store adapter for the startup page. Owns the draft config, seeded from the store on appear.
public struct StartupConnectionContainer: View {
    @Bindable var store: DebugStore
    @State private var config = TargetConnectionConfig()

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        StartupConnectionView(
            form: store.connectionForm(for: config),
            controls: ConnectionControlsModel(status: store.status, isTesting: store.connection.isTesting),
            config: $config,
            onAction: { store.handle($0, draft: $config) }
        )
        .onAppear {
            config = store.connection.config
            store.connection.clearDetailsResult()
        }
        .onChange(of: config.backendID) { store.connection.clearDetailsResult() }
    }
}

/// Store adapter for the connection sheet. Owns the draft config and clears stale diagnostics on appear.
public struct ConnectionSheetContainer: View {
    @Bindable var store: DebugStore
    @State private var config = TargetConnectionConfig()

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some View {
        ConnectionSheet(
            form: store.connectionForm(for: config),
            controls: ConnectionControlsModel(status: store.status, isTesting: store.connection.isTesting),
            config: $config,
            onAction: { store.handle($0, draft: $config) }
        )
        .onAppear {
            config = store.connection.config
            store.connection.clearTestResult()
            store.connection.clearDetailsResult()
        }
        .onChange(of: config.backendID) { store.connection.clearDetailsResult() }
    }
}

extension DebugStore {
    /// The connection form for the draft `config`.
    func connectionForm(for config: TargetConnectionConfig) -> ConnectionFormModel {
        .make(
            descriptors: registry.allDescriptors(),
            config: config,
            testResult: connection.lastTestResult,
            details: ConnectionDetailsModel(status: status, isFetching: connection.isFetchingDetails,
                                            result: connection.lastDetailsResult)
        )
    }

    /// Routes a form intent; a details fetch writes what it finds into the container's `draft`.
    func handle(_ action: ConnectionAction, draft: Binding<TargetConnectionConfig>) {
        guard case .fetchDetails(let config) = action else {
            return handle(action)
        }
        Task {
            let updates = await connection.fetchDetails(config)
            draft.wrappedValue = ConnectionConfigEditor.applying(updates, to: draft.wrappedValue)
        }
    }

    /// Routes intents emitted by the startup page, connection sheet, and form.
    /// Connect / disconnect / dismiss also close the sheet (a no-op on the startup page).
    public func handle(_ action: ConnectionAction) {
        switch action {
        case .test(let config):
            Task { await connection.test(config) }
        case .fetchDetails(let config):
            Task { _ = await connection.fetchDetails(config) }
        case .connect(let config):
            isConnectionSheetPresented = false
            Task { await connect(config: config) }
        case .disconnect:
            Task { await disconnect(killTarget: false) }
            isConnectionSheetPresented = false
        case .dismiss:
            isConnectionSheetPresented = false
        case .clearTestResult:
            connection.clearTestResult()
        }
    }
}
