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
