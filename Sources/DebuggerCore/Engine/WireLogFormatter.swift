import Foundation

/// Formats a backend's own tagged wire / stderr lines routed into the console log.
///
/// Backends tag protocol traffic they log (e.g. `[MI3 >>>] …`); the console offers every
/// line to each registered formatter before falling back to generic highlighting.
public protocol WireLogFormatter: Sendable {
    /// Spans for `line` (trimmed of newlines) if it is one of this backend's tagged lines, else `nil`.
    func format(_ line: String, timestamp: Date?, prettyPrint: Bool) -> [StyledLogSpan]?
}

public extension WireLogFormatter {
    /// The text after `tag` and a space, if `line` starts with it.
    static func body(of line: String, tag: String) -> String? {
        let prefix = tag + " "
        return line.hasPrefix(prefix) ? String(line.dropFirst(prefix.count)) : nil
    }
}
