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
            form: .make(descriptors: store.registry.allDescriptors(), config: config, testResult: store.connection.lastTestResult),
            controls: ConnectionControlsModel(status: store.status, isTesting: store.connection.isTesting),
            config: $config,
            onAction: { store.handle($0) }
        )
        .onAppear { config = store.connection.config }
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
            form: .make(descriptors: store.registry.allDescriptors(), config: config, testResult: store.connection.lastTestResult),
            controls: ConnectionControlsModel(status: store.status, isTesting: store.connection.isTesting),
            config: $config,
            onAction: { store.handle($0) }
        )
        .onAppear {
            config = store.connection.config
            store.connection.clearTestResult()
        }
    }
}

extension DebugStore {
    /// Routes intents emitted by the startup page, connection sheet, and form.
    /// Connect / disconnect / dismiss also close the sheet (a no-op on the startup page).
    public func handle(_ action: ConnectionAction) {
        switch action {
        case .test(let config):
            Task { await connection.test(config) }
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
