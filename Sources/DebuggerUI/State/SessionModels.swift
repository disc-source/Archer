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
