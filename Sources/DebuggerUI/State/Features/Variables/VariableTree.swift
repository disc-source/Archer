import Foundation
import DebuggerCore

/// Pure edits on variable trees (locals / watches).
enum VariableTree {
    /// Attaches `children` to the node with `targetID`, wherever it is in the tree.
    static func replacingChildren(in nodes: [VariableNode], targetID: String, children: [VariableNode]) -> [VariableNode] {
        nodes.map { node in
            var copy = node
            if copy.id == targetID {
                copy.children = children
            } else if let existing = copy.children {
                copy.children = replacingChildren(in: existing, targetID: targetID, children: children)
            }
            return copy
        }
    }

    /// Applies backend value updates (keyed by node id) throughout the tree.
    static func applyingDeltas(to nodes: [VariableNode], deltas: [String: String]) -> [VariableNode] {
        nodes.map { node in
            var copy = node
            if let updated = deltas[copy.id] {
                copy.value = updated
            }
            if let existing = copy.children {
                copy.children = applyingDeltas(to: existing, deltas: deltas)
            }
            return copy
        }
    }
}

/// Pure parsing of debugger evaluation output for the source hover bubble.
enum HoverEvaluation {
    /// Simple identifiers can reuse the frame's locals snapshot instead of a backend round trip.
    static func isSimpleIdentifier(_ expression: String) -> Bool {
        !expression.contains(".") && !expression.contains("->") && !expression.contains("[")
    }

    /// Debugger output that reports a failed evaluation rather than a value.
    static func isEvaluationError(_ value: String) -> Bool {
        let lower = value.lowercased()
        return lower.hasPrefix("error:")
            || lower.hasPrefix("no symbol")
            || lower.contains("use of undeclared identifier")
            || lower.contains("cannot access memory")
            || lower.contains("can't take address")
            || lower.contains("attempt to dereference")
            || lower.contains("indirection requires pointer")
    }

    /// Unknown types are treated as possible pointers.
    static func mayBePointer(typeName: String?) -> Bool {
        guard let typeName else { return true }
        return typeName.contains("*") || typeName.contains("[")
    }

    /// A leading "0x…" token, e.g. the pointer in "0x1000 <buf>".
    static func leadingHexAddress(in raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("0x") || trimmed.hasPrefix("0X") else { return nil }
        let token = trimmed.prefix { ch in
            ch.isHexDigit || ch == "x" || ch == "X"
        }
        return token.count > 2 ? String(token) : nil
    }

    /// The first valid hex address anywhere in debugger output, e.g. "(int *) 0x7ffc…".
    static func firstHexAddress(in raw: String) -> String? {
        let parts = raw.split { ch in
            ch.isWhitespace || ch == "(" || ch == ")" || ch == "," || ch == "<" || ch == ">"
        }
        for part in parts {
            let s = String(part)
            if (s.hasPrefix("0x") || s.hasPrefix("0X")), Address(hexString: s) != nil {
                return s
            }
        }
        return nil
    }
}
