import Foundation
import DebuggerCore

/// Pretty-prints and colorizes GDB/MI3 wire traffic and gdb stderr, both on the terminal
/// (`--log-traffic`) and in the console, where `MI3Transport` routes them tagged
/// `[MI3 >>>]`, `[MI3 <<<]`, `[MI3 !!!]` or `[MI3 stderr]`.
public struct MI3LogFormatter: WireLogFormatter {
    static let directions = [">>>", "<<<", "!!!"]
    static let stderrTag = "[MI3 stderr]"

    public init() {}

    /// Console tag for a wire line in `direction`.
    static func tag(_ direction: String) -> String { "[MI3 \(direction)]" }

    public func format(_ line: String, timestamp: Date?, prettyPrint: Bool) -> [StyledLogSpan]? {
        for direction in Self.directions {
            if let body = Self.body(of: line, tag: Self.tag(direction)) {
                return Self.formatWire(direction: direction, line: body, timestamp: timestamp, prettyPrint: prettyPrint)
            }
        }
        if let body = Self.body(of: line, tag: Self.stderrTag) {
            return Self.formatStderr(body, timestamp: timestamp)
        }
        return nil
    }

    /// Formats a gdb stderr line.
    public static func formatStderr(_ text: String, timestamp: Date? = Date()) -> [StyledLogSpan] {
        LogPrettyFormatter.formatStderr(label: "[GDB stderr]", text: text, timestamp: timestamp)
    }

    /// Pretty-prints a GDB/MI3 wire line (`>>>`, `<<<`, or `!!!`).
    public static func formatWire(
        direction: String,
        line: String,
        timestamp: Date? = Date(),
        prettyPrint: Bool = true
    ) -> [StyledLogSpan] {
        let clean = line.trimmingCharacters(in: .newlines)
        var spans = LogPrettyFormatter.wireHeader(badge: "[GDB/MI3]", direction: direction, timestamp: timestamp)

        if direction == "!!!" {
            spans.append(StyledLogSpan(clean, kind: .statusError))
            return spans
        }

        if clean == "(gdb)" {
            spans.append(StyledLogSpan("(gdb)", kind: .prompt))
            return spans
        }

        if direction == ">>>" {
            appendMI3Command(clean, into: &spans)
            return spans
        }

        appendMI3IncomingRecord(clean, prettyPrint: prettyPrint, into: &spans)
        return spans
    }

    private static func appendMI3Command(_ line: String, into spans: inout [StyledLogSpan]) {
        var idx = line.startIndex
        var tokenDigits = ""
        while idx < line.endIndex, line[idx].isNumber {
            tokenDigits.append(line[idx])
            idx = line.index(after: idx)
        }
        if !tokenDigits.isEmpty {
            spans.append(StyledLogSpan("#\(tokenDigits) ", kind: .number))
        }

        let rest = String(line[idx...])
        let parts = rest.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        if let cmd = parts.first {
            spans.append(StyledLogSpan(String(cmd), kind: .command))
            if parts.count > 1 {
                spans.append(StyledLogSpan(" ", kind: .plain))
                LogPrettyFormatter.appendHighlightedInlineText(String(parts[1]), baseKind: .plain, into: &spans)
            }
        } else {
            spans.append(StyledLogSpan(rest, kind: .plain))
        }
    }

    private static func appendMI3IncomingRecord(
        _ line: String,
        prettyPrint: Bool,
        into spans: inout [StyledLogSpan]
    ) {
        guard let first = line.first else { return }

        // Stream records: ~"console", @"target", &"log"
        if (first == "~" || first == "@" || first == "&"), line.count >= 2 {
            let streamTag: String
            let tagKind: LogTokenKind
            switch first {
            case "~": streamTag = "~console"; tagKind = .badgeDebugger
            case "@": streamTag = "@target"; tagKind = .badgeTarget
            default:  streamTag = "&log"; tagKind = .badgeSystem
            }
            spans.append(StyledLogSpan(streamTag + " ", kind: tagKind))
            let tail = String(line.dropFirst())
            if tail.hasPrefix("\"") && tail.hasSuffix("\"") && tail.count >= 2 {
                let inner = unescapeMIString(String(tail.dropFirst().dropLast()))
                let cleaned = inner.trimmingCharacters(in: .newlines)
                LogPrettyFormatter.appendHighlightedInlineText(cleaned, baseKind: first == "@" ? .string : .plain, into: &spans)
            } else {
                LogPrettyFormatter.appendHighlightedInlineText(tail, baseKind: .plain, into: &spans)
            }
            return
        }

        // Optional leading numeric token
        var idx = line.startIndex
        var tokenDigits = ""
        while idx < line.endIndex, line[idx].isNumber {
            tokenDigits.append(line[idx])
            idx = line.index(after: idx)
        }
        if !tokenDigits.isEmpty {
            spans.append(StyledLogSpan("#\(tokenDigits) ", kind: .number))
        }

        guard idx < line.endIndex else { return }
        let prefixChar = line[idx]
        if "^*+=".contains(prefixChar) {
            idx = line.index(after: idx)
            var recordClass = ""
            while idx < line.endIndex, line[idx] != "," {
                recordClass.append(line[idx])
                idx = line.index(after: idx)
            }

            let badge = "\(prefixChar)\(recordClass)"
            let classKind: LogTokenKind
            if prefixChar == "^" {
                switch recordClass {
                case "done", "connected", "exit": classKind = .statusOK
                case "running": classKind = .directionOut
                case "error": classKind = .statusError
                default: classKind = .command
                }
            } else if prefixChar == "*" {
                classKind = (recordClass == "stopped") ? .statusWarn : .directionOut
            } else {
                classKind = .dimmed
            }

            spans.append(StyledLogSpan(badge, kind: classKind))

            if idx < line.endIndex, line[idx] == "," {
                let payloadStart = line.index(after: idx)
                let payload = String(line[payloadStart...])
                if !payload.isEmpty {
                    if prettyPrint {
                        spans.append(StyledLogSpan("\n", kind: .plain))
                        appendPrettyMI3Payload(payload, baseIndent: 2, into: &spans)
                    } else {
                        spans.append(StyledLogSpan(" ", kind: .plain))
                        appendPrettyMI3Payload(payload, baseIndent: 0, compact: true, into: &spans)
                    }
                }
            }
            return
        }

        LogPrettyFormatter.appendHighlightedInlineText(line, baseKind: .plain, into: &spans)
    }

    /// Recursively pretty-prints and colorizes GDB/MI3 comma-separated `key=val`, `{...}`, `[...]` payloads.
    private static func appendPrettyMI3Payload(
        _ text: String,
        baseIndent: Int,
        compact: Bool = false,
        into spans: inout [StyledLogSpan]
    ) {
        let chars = Array(text)
        var i = 0
        var depth = 0

        func indentString() -> String {
            guard !compact else { return "" }
            return String(repeating: " ", count: baseIndent + depth * 2)
        }

        if !compact {
            spans.append(StyledLogSpan(indentString(), kind: .plain))
        }

        while i < chars.count {
            let ch = chars[i]

            // Quoted string literal
            if ch == "\"" {
                var raw = "\""
                var content = ""
                i += 1
                while i < chars.count {
                    let c = chars[i]
                    raw.append(c)
                    if c == "\\" && i + 1 < chars.count {
                        i += 1
                        let esc = chars[i]
                        raw.append(esc)
                        content.append(esc)
                        i += 1
                        continue
                    }
                    if c == "\"" {
                        i += 1
                        break
                    }
                    content.append(c)
                    i += 1
                }
                let kind: LogTokenKind = LogPrettyFormatter.isHexAddressString(content) ? .address : .string
                spans.append(StyledLogSpan(raw, kind: kind))
                continue
            }

            // Opening brace/bracket
            if ch == "{" || ch == "[" {
                let closeChar: Character = (ch == "{") ? "}" : "]"
                // Keep empty `{}` or `[]` on one line
                if i + 1 < chars.count && chars[i + 1] == closeChar {
                    spans.append(StyledLogSpan("\(ch)\(closeChar)", kind: .punctuation))
                    i += 2
                    continue
                }
                depth += 1
                if compact {
                    spans.append(StyledLogSpan(String(ch), kind: .punctuation))
                } else {
                    spans.append(StyledLogSpan("\(ch)\n", kind: .punctuation))
                    spans.append(StyledLogSpan(indentString(), kind: .plain))
                }
                i += 1
                continue
            }

            // Closing brace/bracket
            if ch == "}" || ch == "]" {
                depth = max(0, depth - 1)
                if compact {
                    spans.append(StyledLogSpan(String(ch), kind: .punctuation))
                } else {
                    spans.append(StyledLogSpan("\n\(indentString())", kind: .plain))
                    spans.append(StyledLogSpan(String(ch), kind: .punctuation))
                }
                i += 1
                continue
            }

            // Comma separator
            if ch == "," {
                if compact {
                    spans.append(StyledLogSpan(", ", kind: .punctuation))
                } else {
                    spans.append(StyledLogSpan(",\n", kind: .punctuation))
                    spans.append(StyledLogSpan(indentString(), kind: .plain))
                }
                i += 1
                continue
            }

            // Identifier / key before '='
            if ch.isLetter || ch == "_" {
                let start = i
                while i < chars.count, (chars[i].isLetter || chars[i].isNumber || chars[i] == "-" || chars[i] == "_") {
                    i += 1
                }
                let word = String(chars[start..<i])
                if i < chars.count && chars[i] == "=" {
                    spans.append(StyledLogSpan(word, kind: .key))
                    spans.append(StyledLogSpan(" = ", kind: .punctuation))
                    i += 1
                } else {
                    spans.append(StyledLogSpan(word, kind: .plain))
                }
                continue
            }

            spans.append(StyledLogSpan(String(ch), kind: .punctuation))
            i += 1
        }
    }

    private static func unescapeMIString(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        var i = s.startIndex
        while i < s.endIndex {
            let c = s[i]
            if c == "\\", s.index(after: i) < s.endIndex {
                let next = s[s.index(after: i)]
                switch next {
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                default:
                    out.append("\\")
                    out.append(next)
                }
                i = s.index(i, offsetBy: 2)
            } else {
                out.append(c)
                i = s.index(after: i)
            }
        }
        return out
    }
}
