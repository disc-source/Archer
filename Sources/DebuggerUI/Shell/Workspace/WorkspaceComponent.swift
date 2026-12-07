import Foundation
import DebuggerCore

/// Every pane and panel a perspective can place. `ComponentHost` maps each to its container.
public enum WorkspaceComponent: String, CaseIterable, Codable, Identifiable, Sendable {
    case source
    case disassembly
    case hex
    case registers
    case localsAndWatches
    case callStack
    case stack
    case console
    case debugger
    case qemuMonitor
    case wireLog
    case breakpoints
    case memoryMap
    case symbols

    public var id: String { rawValue }

    /// Tab label when the component sits in a tab group.
    public var title: String {
        switch self {
        case .source: return "Source"
        case .disassembly: return "Disassembly"
        case .hex: return "Hex Dump"
        case .registers: return "Registers"
        case .localsAndWatches: return "Locals"
        case .callStack: return "Call Stack"
        case .stack: return "Stack"
        case .console: return "Console"
        case .debugger: return DebuggerPanelModel.fallbackName
        case .qemuMonitor: return "QEMU Monitor"
        case .wireLog: return "Wire Log"
        case .breakpoints: return "Breakpoints"
        case .memoryMap: return "Memory Map"
        case .symbols: return "Symbols"
        }
    }

    /// Tab label in a session with the debugger `debuggerName`: the debugger tab takes its
    /// name ("GDB", "LLDB").
    public func title(debuggerName: String?) -> String {
        if self == .debugger, let debuggerName { return debuggerName }
        return title
    }

    /// Data the store fetches when the target stops, but only while this component is visible.
    public var dataNeeds: Set<WorkspaceData> {
        switch self {
        case .disassembly: return [.disassembly]
        case .registers: return [.registers]
        case .hex: return [.hex]
        case .stack: return [.stack, .registers]   // the stack view is anchored at SP
        case .memoryMap: return [.memoryMap]
        case .symbols: return [.symbols]
        case .source, .localsAndWatches, .callStack, .console, .debugger, .qemuMonitor, .wireLog, .breakpoints: return []
        }
    }

    /// Backend features the component needs. Without them its tab is hidden; on its own it
    /// shows why it is empty.
    public var requiredCapabilities: BackendCapabilities {
        switch self {
        case .qemuMonitor: return .monitorCommands
        case .wireLog: return .wireTrafficLog
        case .symbols: return .symbolTable
        default: return []
        }
    }

    public func isAvailable(with capabilities: BackendCapabilities) -> Bool {
        capabilities.isSuperset(of: requiredCapabilities)
    }
}

/// Lazily loaded data sets: fetched only while a visible component needs them.
public enum WorkspaceData: Hashable, Sendable {
    case disassembly
    case registers
    case hex
    case stack
    case memoryMap
    case symbols
}
