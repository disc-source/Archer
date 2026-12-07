import Foundation
import DebuggerCore

/// One selectable backend card in the connection form.
public struct BackendCardModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public let iconName: String
    public let isSelected: Bool
    /// File formats and notable capabilities, shown as small tags.
    public let chips: [String]

    public init(id: String, displayName: String, subtitle: String, iconName: String, isSelected: Bool, chips: [String] = []) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.iconName = iconName
        self.isSelected = isSelected
        self.chips = chips
    }

    public static func make(descriptors: [BackendDescriptor], selectedID: String) -> [BackendCardModel] {
        descriptors.map { desc in
            BackendCardModel(
                id: desc.id,
                displayName: desc.displayName,
                subtitle: desc.subtitle,
                iconName: desc.iconName,
                isSelected: desc.id == selectedID,
                chips: CapabilityChips.make(desc)
            )
        }
    }
}

/// Pure edits applied to the draft connection config by the form.
public enum ConnectionConfigEditor {
    /// Selects a backend; each backend's settings keep their values (or defaults), and each
    /// backend has its own working directory (see `TargetConnectionConfig.selectBackend`).
    public static func selectingBackend(_ id: String, in config: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = config
        config.selectBackend(id)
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

    /// Writes details fetched from the target into the draft.
    public static func applying(_ updates: [String: ConnectionValue], to config: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = config
        for (key, value) in updates {
            config[key] = value
        }
        return config
    }
}

/// State of the "fetch details from the target" refresh button and its report.
public struct ConnectionDetailsModel: Equatable, Sendable {
    public let isFetching: Bool
    /// False while a session is live: stubs serve one client, so a probe would only hang.
    public let canFetch: Bool
    public let result: ConnectionTestResult?

    public init(isFetching: Bool = false, canFetch: Bool = true, result: ConnectionTestResult? = nil) {
        self.isFetching = isFetching
        self.canFetch = canFetch
        self.result = result
    }

    public init(status: SessionStatus, isFetching: Bool, result: ConnectionTestResult?) {
        self.init(isFetching: isFetching, canFetch: !status.isConnected && !isFetching, result: result)
    }
}

/// A field label split for display: "Run to (blank: by language)" shows "Run to" with the
/// parenthetical as a smaller hint beneath, so long labels do not crowd the label column.
public struct ConnectionFieldLabel: Equatable, Sendable {
    public let title: String
    public let hint: String?

    public init(title: String, hint: String?) {
        self.title = title
        self.hint = hint
    }

    public init(_ label: String) {
        let trimmed = label.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix(")"), let open = trimmed.range(of: " ("), open.lowerBound > trimmed.startIndex {
            title = String(trimmed[..<open.lowerBound])
            let hint = trimmed[open.upperBound..<trimmed.index(before: trimmed.endIndex)]
            self.hint = hint.isEmpty ? nil : String(hint)
        } else {
            title = trimmed
            hint = nil
        }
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
    public let details: ConnectionDetailsModel
    /// Problems with the draft's path values, by field key (e.g. a missing working directory).
    public let pathIssues: [String: PathIssue]
    /// What the picked file will give a session; nil when the backend takes no file, or while
    /// the file is being read.
    public let insight: TargetInsightModel?
    /// Targets connected to before (the startup page's Recent list).
    public let recents: [RecentTargetModel]

    public init(
        backends: [BackendCardModel],
        backendID: String,
        rows: [ConnectionFieldRow],
        testResult: ConnectionTestResult?,
        details: ConnectionDetailsModel = ConnectionDetailsModel(),
        pathIssues: [String: PathIssue] = [:],
        insight: TargetInsightModel? = nil,
        recents: [RecentTargetModel] = []
    ) {
        self.backends = backends
        self.backendID = backendID
        self.rows = rows
        self.testResult = testResult
        self.details = details
        self.pathIssues = pathIssues
        self.insight = insight
        self.recents = recents
    }

    public static func make(
        descriptors: [BackendDescriptor],
        config: TargetConnectionConfig,
        testResult: ConnectionTestResult?,
        details: ConnectionDetailsModel = ConnectionDetailsModel(),
        inspection: TargetInspection? = nil,
        perspectives: StartPerspectiveOptions = .none,
        recents: [RecentTargetModel] = []
    ) -> ConnectionFormModel {
        let fields = descriptors.first { $0.id == config.backendID }?.connectionFields ?? []
        let rows = rows(for: fields, config: config)
        return ConnectionFormModel(
            backends: BackendCardModel.make(descriptors: descriptors, selectedID: config.backendID),
            backendID: config.backendID,
            rows: rows,
            testResult: testResult,
            details: details,
            pathIssues: pathIssues(in: rows, config: config),
            insight: TargetInsightModel.make(descriptors: descriptors, config: config, inspection: inspection,
                                             perspectives: perspectives),
            recents: recents
        )
    }

    /// Validates the visible path fields that ask for it, against this Mac's filesystem.
    static func pathIssues(in rows: [ConnectionFieldRow], config: TargetConnectionConfig,
                           fileManager fm: FileManager = .default) -> [String: PathIssue] {
        var issues: [String: PathIssue] = [:]
        for field in rows.flatMap(\.fields) {
            guard case .path(let spec) = field.kind, spec.validatesLocalDirectory else { continue }
            issues[field.key] = PathValidator.directoryIssue(config.string(field), fileManager: fm)
        }
        return issues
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

/// State of the Test / Connect buttons and the error banner.
public struct ConnectionControlsModel: Hashable, Sendable {
    public let isTesting: Bool
    public let isConnecting: Bool
    /// Test and Connect are disabled while either operation is in flight.
    public let isBusy: Bool
    /// Message from the last failed connect attempt.
    public let errorMessage: String?

    public init(status: SessionStatus, isTesting: Bool) {
        self.isTesting = isTesting
        isConnecting = status == .connecting
        isBusy = isTesting || status == .connecting
        if case .error(let message) = status {
            errorMessage = message
        } else {
            errorMessage = nil
        }
    }
}

/// User intents emitted by the startup page and the form.
public enum ConnectionAction: Equatable, Sendable {
    case test(TargetConnectionConfig)
    /// Ask the backend for settings read from the live target (the refresh button by host:port).
    case fetchDetails(TargetConnectionConfig)
    case connect(TargetConnectionConfig)
    /// The draft changed, so the previous diagnostic no longer applies.
    case clearTestResult
    /// Switch to backend `id`, taking the current file along (the insight card's suggestion).
    case switchBackend(String)
    /// Use the file at the path as the target (a drop on the startup page); picks a backend
    /// that debugs it.
    case openFile(String)
    /// Restore the recent target with this id.
    case openRecent(String)
}
