import Foundation

/// Recursive AST representing a parsed GDB/MI3 value.
public indirect enum MI3Value: Equatable, Sendable {
    case string(String)
    case tuple([String: MI3Value])
    case list([MI3Value])
    case namedList([(String, MI3Value)])

    public static func == (lhs: MI3Value, rhs: MI3Value) -> Bool {
        switch (lhs, rhs) {
        case (.string(let a), .string(let b)):
            return a == b
        case (.tuple(let a), .tuple(let b)):
            return a == b
        case (.list(let a), .list(let b)):
            return a == b
        case (.namedList(let a), .namedList(let b)):
            guard a.count == b.count else { return false }
            return zip(a, b).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 }
        default:
            return false
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var tupleValue: [String: MI3Value]? {
        if case .tuple(let t) = self { return t }
        return nil
    }

    public var listValue: [MI3Value]? {
        if case .list(let l) = self { return l }
        return nil
    }

    public var namedListValue: [(String, MI3Value)]? {
        if case .namedList(let nl) = self { return nl }
        return nil
    }

    public subscript(key: String) -> MI3Value? {
        tupleValue?[key]
    }
}

public enum MI3Record: Equatable, Sendable {
    case result(token: UInt64?, resultClass: String, results: [String: MI3Value])
    case execAsync(token: UInt64?, asyncClass: String, results: [String: MI3Value])
    case statusAsync(token: UInt64?, asyncClass: String, results: [String: MI3Value])
    case notifyAsync(token: UInt64?, asyncClass: String, results: [String: MI3Value])
    case consoleStream(String)
    case targetStream(String)
    case logStream(String)
    case prompt
    case rawLine(String)
    /// Not from gdb: `MI3Transport`'s own `--log-traffic` copy of a wire line, tagged for
    /// `MI3LogFormatter`.
    case wireLog(String)
}
