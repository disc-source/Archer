import Foundation

/// Browser-style Back/Forward address navigation history (Cmd+[ / Cmd+]).
public struct NavigationHistory: Sendable {
    private var stack: [Address] = []
    private var cursor: Int = -1
    private let maxEntries: Int

    public init(maxEntries: Int = 128) {
        self.maxEntries = maxEntries
    }

    public var canGoBack: Bool { cursor > 0 }
    public var canGoForward: Bool { cursor >= 0 && cursor < stack.count - 1 }
    public var current: Address? { cursor >= 0 && cursor < stack.count ? stack[cursor] : nil }

    /// Records a jump: where the view was (`origin`, when known), then where it went, so Back
    /// returns to the place the jump started from.
    public mutating func recordJump(from origin: Address?, to address: Address) {
        if let origin { push(origin) }
        push(address)
    }

    /// Whether a stop belongs in the history. Steps stay out of it, so Back goes to the last
    /// jump instead of the previous instruction; a breakpoint, watchpoint or signal hit while
    /// stepping still counts. `followsStep` is whether Archer's last resume was a step, for
    /// backends that report a step's stop without a stepping reason.
    public static func records(_ reason: StopReason, followsStep: Bool) -> Bool {
        switch reason {
        case .breakpointHit, .watchpointTrigger, .signalReceived: return true
        case .endSteppingRange, .functionFinished, .exited: return false
        case .paused, .unknown: return !followsStep
        }
    }

    public mutating func push(_ address: Address) {
        if current == address { return }
        if cursor < stack.count - 1 {
            stack.removeSubrange((cursor + 1)...)
        }
        stack.append(address)
        if stack.count > maxEntries {
            stack.removeFirst()
        }
        cursor = stack.count - 1
    }

    public mutating func goBack() -> Address? {
        guard canGoBack else { return nil }
        cursor -= 1
        return stack[cursor]
    }

    public mutating func goForward() -> Address? {
        guard canGoForward else { return nil }
        cursor += 1
        return stack[cursor]
    }
}
