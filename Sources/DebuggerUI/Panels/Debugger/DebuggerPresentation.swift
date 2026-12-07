import Foundation
import DebuggerCore

/// Which debugger-tab streams are visible. Program output, QEMU monitor and wire traffic have
/// their own panels and never show here.
public enum DebuggerStreamFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "All"
    case debugger = "Debugger"
    case logs = "Logs"

    public var id: String { rawValue }

    public func matches(_ stream: ConsoleStream) -> Bool {
        switch self {
        case .all:      return DebuggerPanelModel.streams.contains(stream)
        case .debugger: return stream == .debugger
        case .logs:     return stream == .log
        }
    }
}

/// Complete input for the debugger panel view: the session's gdb / lldb command line, its
/// replies, and status and stderr logs.
public struct DebuggerPanelModel: Equatable, Sendable {
    public let rows: [ConsoleRowModel]
    /// `(gdb)`, `(lldb)`…, from the session's debugger.
    public let prompt: String
    public let placeholder: String

    /// Streams the debugger panel shows, and clears.
    public static let streams: Set<ConsoleStream> = [.debugger, .log]
    /// Name used before a backend is known.
    public static let fallbackName = "Debugger"

    public init(rows: [ConsoleRowModel], prompt: String, placeholder: String) {
        self.rows = rows
        self.prompt = prompt
        self.placeholder = placeholder
    }

    /// The prompt shown for, and echoed before, commands to the debugger `name`.
    public static func prompt(for name: String?) -> String {
        "(\((name ?? fallbackName).lowercased()))"
    }

    public static func make(lines: [ConsoleLine], filter: DebuggerStreamFilter, prettyPrint: Bool,
                            debuggerName: String?) -> DebuggerPanelModel {
        DebuggerPanelModel(
            rows: lines
                .filter { filter.matches($0.stream) }
                .map { ConsoleRowModel(line: $0, prettyPrint: prettyPrint) },
            prompt: prompt(for: debuggerName),
            placeholder: "Enter \(debuggerName ?? fallbackName.lowercased()) command…"
        )
    }
}

/// User intents emitted by the debugger panel.
public enum DebuggerPanelAction: Hashable, Sendable {
    case execute(command: String)
    case clear
}
