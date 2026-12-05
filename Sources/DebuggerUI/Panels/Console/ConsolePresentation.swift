import Foundation
import DebuggerCore

/// Which console streams are visible.
public enum ConsoleStreamFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case debugger = "Console"
    case target = "Target"
    case logs = "Wire / Logs"

    public var id: String { rawValue }

    public func matches(_ stream: ConsoleStream) -> Bool {
        switch self {
        case .all:      return true
        case .debugger: return stream == .debugger || stream == .monitor
        case .target:   return stream == .target
        case .logs:     return stream == .log
        }
    }
}

/// Where a typed command is sent.
public enum ConsoleInputMode: String, CaseIterable, Identifiable, Hashable, Sendable {
    case debugger = "Debugger Console"
    case monitor = "QEMU Monitor"

    public var id: String { rawValue }

    public var prompt: String {
        switch self {
        case .debugger: return "(gdb)"
        case .monitor:  return "(qemu)"
        }
    }

    public var placeholder: String {
        switch self {
        case .debugger: return "Enter debugger command…"
        case .monitor:  return "Enter QEMU monitor command…"
        }
    }
}

/// Display-ready data for one console line.
public struct ConsoleRowModel: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let stream: ConsoleStream
    /// Already chosen between pretty and compact rendering.
    public let spans: [StyledLogSpan]

    public init(id: UUID = UUID(), stream: ConsoleStream, spans: [StyledLogSpan]) {
        self.id = id
        self.stream = stream
        self.spans = spans
    }

    public init(line: ConsoleLine, prettyPrint: Bool) {
        self.init(id: line.id, stream: line.stream, spans: prettyPrint ? line.prettySpans : line.compactSpans)
    }
}

/// Complete input for the console panel view.
public struct ConsolePanelModel: Equatable, Sendable {
    public let rows: [ConsoleRowModel]
    /// Quick QEMU monitor command buttons; empty when the backend has no monitor support.
    public let monitorShortcuts: [String]

    public static let defaultMonitorShortcuts = ["info mem", "info registers", "system_reset"]
    public static let empty = ConsolePanelModel(rows: [], monitorShortcuts: [])

    public init(rows: [ConsoleRowModel], monitorShortcuts: [String]) {
        self.rows = rows
        self.monitorShortcuts = monitorShortcuts
    }

    public static func make(
        lines: [ConsoleLine],
        filter: ConsoleStreamFilter,
        prettyPrint: Bool,
        supportsMonitor: Bool
    ) -> ConsolePanelModel {
        ConsolePanelModel(
            rows: lines
                .filter { filter.matches($0.stream) }
                .map { ConsoleRowModel(line: $0, prettyPrint: prettyPrint) },
            monitorShortcuts: supportsMonitor ? defaultMonitorShortcuts : []
        )
    }
}

/// User intents emitted by the console panel.
public enum ConsolePanelAction: Hashable, Sendable {
    case execute(command: String, mode: ConsoleInputMode)
    case clear
}
