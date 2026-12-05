import DebuggerCore

public enum SessionStatus: Equatable, Sendable {
    case disconnected
    case connecting
    case running
    case paused(StopInfo)
    case error(String)

    public var label: String {
        switch self {
        case .disconnected: return "Disconnected"
        case .connecting: return "Connecting…"
        case .running: return "Running"
        case .paused(let stop): return stop.reason.rawValue
        case .error: return "Error"
        }
    }

    public var isExited: Bool {
        if case .paused(let stop) = self, stop.reason == .exited { return true }
        return false
    }

    public var isPaused: Bool {
        if case .paused(let stop) = self, stop.reason != .exited { return true }
        return false
    }

    public var isConnected: Bool {
        switch self {
        case .running, .paused: return true
        default: return false
        }
    }
}

public enum WorkspacePerspective: Int, CaseIterable, Identifiable, Sendable {
    case sourceFirst = 1
    case hybrid = 2
    case reversing = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .sourceFirst: return "Source"
        case .hybrid: return "Hybrid"
        case .reversing: return "Low-Level"
        }
    }

    public var shortcutHint: String { "⌘\(rawValue)" }
}

public enum BottomDrawerTab: String, CaseIterable, Identifiable, Sendable {
    case hex = "Hex Dump"
    case stack = "Stack"
    case console = "Console"
    case breakpoints = "Breakpoints"
    case memoryMap = "Memory Map"

    public var id: String { rawValue }
}
