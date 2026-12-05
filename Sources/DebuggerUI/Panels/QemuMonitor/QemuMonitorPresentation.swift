import Foundation
import DebuggerCore

/// Complete input for the QEMU monitor panel view.
public struct QemuMonitorPanelModel: Equatable, Sendable {
    /// Monitor commands and their output, oldest first.
    public let rows: [ConsoleRowModel]
    /// Quick command buttons.
    public let shortcuts: [String]
    /// False when the backend has no monitor (`.monitorCommands`): the panel shows why instead.
    public let isAvailable: Bool
    /// Commands run only while connected.
    public let canExecute: Bool

    public static let prompt = "(qemu)"
    public static let placeholder = "Enter QEMU monitor command…"
    public static let unavailableMessage = "This backend has no QEMU monitor."
    public static let defaultShortcuts = ["info mem", "info registers", "system_reset"]

    public init(rows: [ConsoleRowModel], shortcuts: [String], isAvailable: Bool, canExecute: Bool) {
        self.rows = rows
        self.shortcuts = shortcuts
        self.isAvailable = isAvailable
        self.canExecute = canExecute
    }

    public static func make(lines: [ConsoleLine], capabilities: BackendCapabilities, status: SessionStatus) -> QemuMonitorPanelModel {
        let available = capabilities.contains(.monitorCommands)
        return QemuMonitorPanelModel(
            rows: lines
                .filter { $0.stream == .monitor }
                .map { ConsoleRowModel(line: $0, prettyPrint: true) },
            shortcuts: available ? defaultShortcuts : [],
            isAvailable: available,
            canExecute: available && status.isConnected
        )
    }
}

/// User intents emitted by the QEMU monitor panel.
public enum QemuMonitorPanelAction: Hashable, Sendable {
    case execute(command: String)
    case clear
}
