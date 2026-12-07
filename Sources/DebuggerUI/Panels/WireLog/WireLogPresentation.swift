import Foundation
import DebuggerCore

/// Complete input for the wire log panel view: the protocol traffic with gdb / lldb-dap.
public struct WireLogPanelModel: Equatable, Sendable {
    /// Wire lines, oldest first.
    public let rows: [ConsoleRowModel]
    /// False when the backend doesn't log its traffic (`.wireTrafficLog`): the panel shows why.
    public let isAvailable: Bool

    public static let unavailableMessage = "Launch Archer with --log-traffic to log the traffic with the debugger."

    public init(rows: [ConsoleRowModel], isAvailable: Bool) {
        self.rows = rows
        self.isAvailable = isAvailable
    }

    public static func make(lines: [ConsoleLine], capabilities: BackendCapabilities, prettyPrint: Bool) -> WireLogPanelModel {
        WireLogPanelModel(
            rows: lines
                .filter { $0.stream == .wire }
                .map { ConsoleRowModel(line: $0, prettyPrint: prettyPrint) },
            isAvailable: capabilities.contains(.wireTrafficLog)
        )
    }
}

/// User intents emitted by the wire log panel.
public enum WireLogPanelAction: Hashable, Sendable {
    case clear
}
