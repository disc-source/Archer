import Foundation

/// Computes diffs between consecutive stop snapshots so the UI highlights what just mutated.
public enum DiffEngine {
    public static func changedRegisters(
        previous: [RegisterValue],
        current: [RegisterValue]
    ) -> Set<String> {
        guard !previous.isEmpty else { return [] }
        let prevMap = Dictionary(uniqueKeysWithValues: previous.map { ($0.name, $0.rawHex) })
        var changed = Set<String>()
        for reg in current {
            if let old = prevMap[reg.name], old != reg.rawHex {
                changed.insert(reg.name)
            }
        }
        return changed
    }

    public static func changedMemoryOffsets(
        previous: MemoryChunk?,
        current: MemoryChunk
    ) -> Set<Int> {
        guard let previous, previous.address == current.address, previous.space == current.space else {
            return []
        }
        let count = min(previous.bytes.count, current.bytes.count)
        var changed = Set<Int>()
        for i in 0..<count {
            if previous.bytes[i] != current.bytes[i] {
                changed.insert(i)
            }
        }
        return changed
    }

    public static func changedVariables(
        previous: [VariableNode],
        current: [VariableNode]
    ) -> Set<String> {
        guard !previous.isEmpty else { return [] }
        let prevMap = flattenValues(previous)
        let currMap = flattenValues(current)
        var changed = Set<String>()
        for (key, value) in currMap {
            if let old = prevMap[key], old != value {
                changed.insert(key)
            }
        }
        return changed
    }

    private static func flattenValues(_ nodes: [VariableNode]) -> [String: String] {
        var result: [String: String] = [:]
        for node in nodes {
            result[node.name] = node.value
            if let children = node.children {
                for (k, v) in flattenValues(children) {
                    result["\(node.name).\(k)"] = v
                }
            }
        }
        return result
    }
}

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
