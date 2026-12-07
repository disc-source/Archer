import Foundation
import Observation
import DebuggerCore

/// Persisted connection configuration and the "Test Connection" diagnostic.
@Observable
@MainActor
public final class ConnectionStore {
    static let savedConfigKey = "dev.sahayaraj.archer.lastConnectionConfig"
    static let recentTargetsKey = "dev.sahayaraj.archer.recentTargets"

    public let registry: BackendRegistry
    /// The last config saved by a test or connect; seeds the connection form.
    public private(set) var config: TargetConnectionConfig
    public private(set) var isTesting = false
    public private(set) var lastTestResult: ConnectionTestResult?
    public private(set) var isFetchingDetails = false
    /// Report of the last details fetch; kept when the draft changes (the fetch itself changes it).
    public private(set) var lastDetailsResult: ConnectionTestResult?
    /// What was read from the draft's target file (see `inspect`).
    public private(set) var inspection: TargetInspection?
    /// Targets connected to before, newest first.
    public private(set) var recentTargets: [RecentTarget]
    /// How each recent target's file looks now, by id (see `refreshRecentStates`).
    public private(set) var recentStates: [String: RecentTargetState] = [:]

    @ObservationIgnored private let defaults: UserDefaults

    public init(registry: BackendRegistry, defaults: UserDefaults) {
        self.registry = registry
        self.defaults = defaults
        self.config = Self.restoredConfig(
            from: defaults.data(forKey: Self.savedConfigKey),
            availableBackendIDs: registry.allDescriptors().map(\.id)
        )
        self.recentTargets = defaults.data(forKey: Self.recentTargetsKey)
            .flatMap { try? JSONDecoder().decode([RecentTarget].self, from: $0) } ?? []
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

    // MARK: - Target file

    /// The inspection request for `config`'s target file; nil when its backend takes no file.
    public func inspectionRequest(for config: TargetConnectionConfig) -> TargetInspectionRequest? {
        registry.allDescriptors().first { $0.id == config.backendID }?.targetFiles?.request(for: config)
    }

    /// Reads the draft's target file off the main actor and keeps the result in `inspection`.
    /// A result that arrives after the draft moved on to another file is still kept: the form
    /// shows it only while it matches the draft.
    public func inspect(_ config: TargetConnectionConfig) async {
        guard let request = inspectionRequest(for: config) else { return }
        guard !request.path.isEmpty else {
            inspection = TargetInspection(request: request, info: nil)
            return
        }
        let info = await Task.detached(priority: .userInitiated) { request.inspect() }.value
        inspection = TargetInspection(request: request, info: info)
    }

    /// What `config`'s target offers, from the last inspection when it matches, else read now.
    public func assessment(for config: TargetConnectionConfig) -> TargetAssessment? {
        let descriptors = registry.allDescriptors()
        guard let backend = descriptors.first(where: { $0.id == config.backendID }),
              let request = backend.targetFiles?.request(for: config) else { return nil }
        let info = inspection?.request == request ? inspection?.info : request.inspect()
        return TargetAssessment.make(info: info, request: request, backend: backend, all: descriptors)
    }

    // MARK: - Recent targets

    /// Records `config` as the newest recent target.
    func recordRecent(_ config: TargetConnectionConfig) {
        let request = inspectionRequest(for: config)
        let info = inspection?.request == request ? inspection?.info : request?.inspect()
        guard let entry = RecentTargets.entry(for: config, descriptors: registry.allDescriptors(), uuid: info?.uuid) else { return }
        recentTargets = RecentTargets.recording(entry, in: recentTargets)
        recentStates[entry.id] = .unchanged
        if let data = try? JSONEncoder().encode(recentTargets) {
            defaults.set(data, forKey: Self.recentTargetsKey)
        }
    }

    /// Checks each recent target's file off the main actor: gone, or rebuilt since.
    public func refreshRecentStates() async {
        let list = recentTargets
        let states = await Task.detached(priority: .utility) { () -> [String: RecentTargetState] in
            var states: [String: RecentTargetState] = [:]
            for entry in list {
                guard FileManager.default.fileExists(atPath: entry.path) else {
                    states[entry.id] = .missing
                    continue
                }
                let uuid = entry.uuid == nil ? nil : BinaryInspector.inspect(path: entry.path)?.uuid
                states[entry.id] = entry.uuid != nil && uuid != entry.uuid ? .rebuilt : .unchanged
            }
            return states
        }.value
        recentStates = states
    }

    public func clearDetailsResult() {
        lastDetailsResult = nil
    }

    public func clearTestResult() {
        lastTestResult = nil
    }
}
