import Foundation
import DebuggerCore

/// Display-ready data for one breakpoint row.
public struct BreakpointRowModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let idLabel: String
    public let kind: BreakpointKind
    public let isHardware: Bool
    /// Symbol when resolved, otherwise the location as the user typed it.
    public let title: String
    public let addressText: String?
    /// "if <cond>", present only for a non-empty condition.
    public let conditionBadge: String?
    /// "log: <msg>", present only for a non-empty log message.
    public let logText: String?
    public let hitsText: String
    public let isEnabled: Bool
    /// Current condition, used to seed the edit popover ("" when none).
    public let editableCondition: String

    public init(
        id: String,
        kind: BreakpointKind,
        title: String,
        addressText: String? = nil,
        conditionBadge: String? = nil,
        logText: String? = nil,
        hitsText: String = "hits: 0",
        isEnabled: Bool = true,
        editableCondition: String = ""
    ) {
        self.id = id
        self.idLabel = "#\(id)"
        self.kind = kind
        self.isHardware = kind == .hardware
        self.title = title
        self.addressText = addressText
        self.conditionBadge = conditionBadge
        self.logText = logText
        self.hitsText = hitsText
        self.isEnabled = isEnabled
        self.editableCondition = editableCondition
    }

    public init(breakpoint bp: Breakpoint) {
        self.init(
            id: bp.id,
            kind: bp.kind,
            title: bp.symbol ?? bp.originalLocation,
            addressText: bp.address?.shortHex,
            conditionBadge: bp.condition.flatMap { $0.isEmpty ? nil : "if \($0)" },
            logText: bp.logMessage.flatMap { $0.isEmpty ? nil : "log: \($0)" },
            hitsText: "hits: \(bp.hitCount)",
            isEnabled: bp.enabled,
            editableCondition: bp.condition ?? ""
        )
    }
}

/// The "add breakpoint" form's input, plus the rules that turn it into a `BreakpointSpec`.
public struct BreakpointDraft: Hashable, Sendable {
    public var kind: BreakpointKind
    public var location: String
    public var condition: String
    public var logMessage: String

    public init(kind: BreakpointKind = .hardware, location: String = "", condition: String = "", logMessage: String = "") {
        self.kind = kind
        self.location = location
        self.condition = condition
        self.logMessage = logMessage
    }

    /// The log-message field is shown only for logpoints.
    public var showsLogMessage: Bool { kind == .logpoint }

    /// The spec to submit, or nil when the location is blank.
    public var spec: BreakpointSpec? {
        let loc = location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !loc.isEmpty else { return nil }
        let cond = condition.trimmingCharacters(in: .whitespacesAndNewlines)
        let log = logMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        return BreakpointSpec(
            kind: kind,
            location: loc,
            condition: cond.isEmpty ? nil : cond,
            logMessage: (kind == .logpoint && !log.isEmpty) ? log : nil
        )
    }

    /// Clears the text fields after a successful add, keeping the selected kind.
    public mutating func reset() {
        location = ""
        condition = ""
        logMessage = ""
    }
}

/// Complete input for the breakpoints panel view.
public struct BreakpointsPanelModel: Hashable, Sendable {
    public let rows: [BreakpointRowModel]

    public static let empty = BreakpointsPanelModel(rows: [])

    public init(rows: [BreakpointRowModel]) {
        self.rows = rows
    }

    public static func make(breakpoints: [Breakpoint]) -> BreakpointsPanelModel {
        BreakpointsPanelModel(rows: breakpoints.map(BreakpointRowModel.init(breakpoint:)))
    }
}

/// User intents emitted by the breakpoints panel.
public enum BreakpointsPanelAction: Equatable, Sendable {
    case add(BreakpointSpec)
    case remove(id: String)
    case setEnabled(id: String, enabled: Bool)
    case setCondition(id: String, condition: String)
}
