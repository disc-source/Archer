import Foundation
import Observation
import DebuggerCore

/// Persisted connection configuration and the "Test Connection" diagnostic.
@Observable
@MainActor
public final class ConnectionStore {
    static let savedConfigKey = "dev.sahayaraj.archer.lastConnectionConfig"

    public let registry: BackendRegistry
    /// The last config saved by a test or connect; seeds the connection form.
    public private(set) var config: TargetConnectionConfig
    public private(set) var isTesting = false
    public private(set) var lastTestResult: ConnectionTestResult?
    public private(set) var isFetchingDetails = false
    /// Report of the last details fetch; kept when the draft changes (the fetch itself changes it).
    public private(set) var lastDetailsResult: ConnectionTestResult?

    @ObservationIgnored private let defaults: UserDefaults

    public init(registry: BackendRegistry, defaults: UserDefaults) {
        self.registry = registry
        self.defaults = defaults
        self.config = Self.restoredConfig(
            from: defaults.data(forKey: Self.savedConfigKey),
            availableBackendIDs: registry.allDescriptors().map(\.id)
        )
    }

    /// Decodes the saved config, falling back to the first registered backend when the saved
    /// backend is gone or nothing was saved.
    static func restoredConfig(from data: Data?, availableBackendIDs: [String]) -> TargetConnectionConfig {
        if let data, var decoded = try? JSONDecoder().decode(TargetConnectionConfig.self, from: data) {
            if !availableBackendIDs.contains(decoded.backendID) {
                decoded.backendID = availableBackendIDs.first ?? "mock"
            }
            return decoded
        }
        var config = TargetConnectionConfig()
        if let first = availableBackendIDs.first {
            config.backendID = first
        }
        return config
    }

    public func save(_ config: TargetConnectionConfig) {
        self.config = config
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: Self.savedConfigKey)
        }
    }

    /// Uses `config` for this launch without saving it (e.g. command-line overrides).
    public func use(_ config: TargetConnectionConfig) {
        self.config = config
    }

    /// Probes the target with a throwaway backend instance; never affects the live session.
    public func test(_ config: TargetConnectionConfig) async {
        save(config)
        isTesting = true
        lastTestResult = nil
        defer { isTesting = false }

        guard let probeBackend = registry.makeBackend(id: config.backendID) else {
            lastTestResult = ConnectionTestResult(
                success: false,
                summary: "Unknown backend '\(config.backendID)'",
                checks: []
            )
            return
        }
        lastTestResult = await probeBackend.testConnection(config: config)
    }

    /// Reads settings from the target with a throwaway backend; never affects the live session.
    /// Returns the values to write into the draft.
    public func fetchDetails(_ config: TargetConnectionConfig) async -> [String: ConnectionValue] {
        guard !isFetchingDetails else { return [:] }
        isFetchingDetails = true
        lastDetailsResult = nil
        defer { isFetchingDetails = false }

        guard let probeBackend = registry.makeBackend(id: config.backendID) else {
            lastDetailsResult = ConnectionTestResult(success: false, summary: "Unknown backend '\(config.backendID)'", checks: [])
            return [:]
        }
        let result = await probeBackend.fetchConnectionDetails(config: config)
        lastDetailsResult = result.report
        return result.updates
    }

    public func clearDetailsResult() {
        lastDetailsResult = nil
    }

    public func clearTestResult() {
        lastTestResult = nil
    }
}
