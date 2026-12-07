import DebuggerCore

/// One selectable backend card in the connection form.
public struct BackendCardModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public let iconName: String
    public let isSelected: Bool

    public init(id: String, displayName: String, subtitle: String, iconName: String, isSelected: Bool) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.iconName = iconName
        self.isSelected = isSelected
    }

    public static func make(descriptors: [BackendDescriptor], selectedID: String) -> [BackendCardModel] {
        descriptors.map { desc in
            BackendCardModel(
                id: desc.id,
                displayName: desc.displayName,
                subtitle: desc.subtitle,
                iconName: desc.iconName,
                isSelected: desc.id == selectedID
            )
        }
    }
}

/// Pure edits applied to the draft connection config by the form.
public enum ConnectionConfigEditor {
    /// Selects a backend; each backend's settings keep their values (or defaults).
    public static func selectingBackend(_ id: String, in config: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = config
        config.backendID = id
        return config
    }

    /// Fills the settings `field` derives from the path it holds (see `ConnectionDerivation`).
    /// Only empty settings are filled unless `overwrite` is set.
    public static func applyingDerivations(
        of field: ConnectionField,
        in config: TargetConnectionConfig,
        overwrite: Bool
    ) -> TargetConnectionConfig {
        guard !field.derives.isEmpty else { return config }
        return ConnectionDerivation.apply(field.derives, path: config.string(field), to: config, overwrite: overwrite)
    }
}

/// Settings fields laid out on one form row.
public struct ConnectionFieldRow: Identifiable, Equatable, Sendable {
    public let fields: [ConnectionField]
    public var id: String { fields.map(\.key).joined(separator: "+") }

    public init(fields: [ConnectionField]) {
        self.fields = fields
    }
}

/// Everything the backend / configuration / diagnostics form shows, apart from the draft config.
public struct ConnectionFormModel: Equatable, Sendable {
    public let backends: [BackendCardModel]
    public let backendID: String
    /// The selected backend's visible settings; empty when it has none (or is unknown).
    public let rows: [ConnectionFieldRow]
    public let testResult: ConnectionTestResult?

    public init(backends: [BackendCardModel], backendID: String, rows: [ConnectionFieldRow], testResult: ConnectionTestResult?) {
        self.backends = backends
        self.backendID = backendID
        self.rows = rows
        self.testResult = testResult
    }

    public static func make(descriptors: [BackendDescriptor], config: TargetConnectionConfig, testResult: ConnectionTestResult?) -> ConnectionFormModel {
        let fields = descriptors.first { $0.id == config.backendID }?.connectionFields ?? []
        return ConnectionFormModel(
            backends: BackendCardModel.make(descriptors: descriptors, selectedID: config.backendID),
            backendID: config.backendID,
            rows: rows(for: fields, config: config),
            testResult: testResult
        )
    }

    /// The fields whose conditions hold, grouped into rows by `sharesRow`.
    static func rows(for fields: [ConnectionField], config: TargetConnectionConfig) -> [ConnectionFieldRow] {
        var rows: [[ConnectionField]] = []
        for field in fields where isVisible(field, among: fields, config: config) {
            if field.sharesRow, !rows.isEmpty {
                rows[rows.count - 1].append(field)
            } else {
                rows.append([field])
            }
        }
        return rows.map(ConnectionFieldRow.init(fields:))
    }

    static func isVisible(_ field: ConnectionField, among fields: [ConnectionField], config: TargetConnectionConfig) -> Bool {
        guard let condition = field.visibleWhen else { return true }
        let current = fields.first { $0.key == condition.key }.map(config.value) ?? config[condition.key]
        return current.map(condition.values.contains) ?? false
    }
}

/// State of the Test / Connect / Disconnect buttons and the error banner.
public struct ConnectionControlsModel: Hashable, Sendable {
    public let isTesting: Bool
    public let isConnecting: Bool
    /// Test and Connect are disabled while either operation is in flight.
    public let isBusy: Bool
    /// Disconnect is only offered while a session is live.
    public let canDisconnect: Bool
    /// Message from the last failed connect attempt.
    public let errorMessage: String?

    public init(status: SessionStatus, isTesting: Bool) {
        self.isTesting = isTesting
        isConnecting = status == .connecting
        isBusy = isTesting || status == .connecting
        canDisconnect = status.isConnected
        if case .error(let message) = status {
            errorMessage = message
        } else {
            errorMessage = nil
        }
    }
}

/// User intents emitted by the startup page, the connection sheet, and the form.
public enum ConnectionAction: Equatable, Sendable {
    case test(TargetConnectionConfig)
    case connect(TargetConnectionConfig)
    case disconnect
    case dismiss
    /// The draft changed, so the previous diagnostic no longer applies.
    case clearTestResult
}
