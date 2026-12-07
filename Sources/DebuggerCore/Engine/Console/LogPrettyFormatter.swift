import Foundation

/// Semantic token kinds emitted by `LogPrettyFormatter` so both terminal ANSI output
/// and SwiftUI `AttributedString` views share identical pretty-printing and highlighting.
public enum LogTokenKind: Hashable, Sendable {
    case plain
    case timestamp
    case badgeDebugger
    case badgeMonitor
    case badgeTarget
    case badgeSystem
    case directionOut
    case directionIn
    case directionErr
    case prompt
    case command
    case statusOK
    case statusWarn
    case statusError
    case key
    case string
    case number
    case address
    case boolean
    case nullValue
    case punctuation
    case dimmed
}

public struct StyledLogSpan: Equatable, Sendable {
    public let text: String
    public let kind: LogTokenKind

    public init(_ text: String, kind: LogTokenKind = .plain) {
        self.text = text
        self.kind = kind
    }
}

/// Backend-neutral pretty printer and colorizer for debugger console logs, plus the
/// span building blocks (JSON, inline highlighting, wire headers) backends use to
/// format their own protocol traffic via `WireLogFormatter`.
public enum LogPrettyFormatter {
    private static let timeLock = NSLock()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    public static func formatTimestamp(_ date: Date = Date()) -> String {
        timeLock.lock()
        defer { timeLock.unlock() }
        return timeFormatter.string(from: date)
    }

    /// True unless the user opted out via `NO_COLOR` (https://no-color.org).
    public static var ansiColorEnabledByDefault: Bool {
        let env = ProcessInfo.processInfo.environment
        if let noColor = env["NO_COLOR"], !noColor.isEmpty {
            return false
        }
        return true
    }

    // MARK: - High-Level Formatters

    /// Opening spans of a backend wire line: `HH:mm:ss.SSS [BADGE] >>> `.
    public static func wireHeader(badge: String, direction: String, timestamp: Date?) -> [StyledLogSpan] {
        var spans: [StyledLogSpan] = []
        if let timestamp {
            spans.append(StyledLogSpan(formatTimestamp(timestamp) + " ", kind: .timestamp))
        }
        spans.append(StyledLogSpan(badge, kind: .badgeDebugger))
        spans.append(StyledLogSpan(" ", kind: .plain))
        spans.append(StyledLogSpan(direction, kind: directionKind(direction)))
        spans.append(StyledLogSpan(" ", kind: .plain))
        return spans
    }

    /// Formats a debugger process's stderr line under `label` (e.g. `[GDB stderr]`).
    public static func formatStderr(
        label: String,
        text: String,
        timestamp: Date? = Date()
    ) -> [StyledLogSpan] {
        let clean = text.trimmingCharacters(in: .newlines)
        var spans: [StyledLogSpan] = []
        if let timestamp {
            spans.append(StyledLogSpan(formatTimestamp(timestamp) + " ", kind: .timestamp))
        }
        spans.append(StyledLogSpan(label, kind: .directionErr))
        spans.append(StyledLogSpan(" ", kind: .plain))
        spans.append(StyledLogSpan(clean, kind: .statusError))
        return spans
    }

    /// Formats any in-app console entry. Each of `wireFormatters` is offered the line first,
    /// so backends render their own tagged wire traffic; otherwise raw JSON, prompts,
    /// addresses, errors, warnings, and key=value pairs are highlighted generically.
    public static func formatConsoleEntry(
        stream: ConsoleStream,
        text: String,
        timestamp: Date? = nil,
        prettyPrint: Bool = true,
        wireFormatters: [any WireLogFormatter] = []
    ) -> [StyledLogSpan] {
        let trimmed = text.trimmingCharacters(in: .newlines)
        guard !trimmed.isEmpty else { return [] }

        for formatter in wireFormatters {
            if let spans = formatter.format(trimmed, timestamp: timestamp, prettyPrint: prettyPrint) {
                return spans
            }
        }

        var spans: [StyledLogSpan] = []
        if let timestamp {
            spans.append(StyledLogSpan(formatTimestamp(timestamp) + " ", kind: .timestamp))
        }

        switch stream {
        case .debugger:
            spans.append(StyledLogSpan("[DBG] ", kind: .badgeDebugger))
        case .target:
            spans.append(StyledLogSpan("[OUT] ", kind: .badgeTarget))
        case .monitor:
            spans.append(StyledLogSpan("[QEMU] ", kind: .badgeMonitor))
        case .log:
            spans.append(StyledLogSpan("[LOG] ", kind: .badgeSystem))
        case .wire:
            spans.append(StyledLogSpan("[WIRE] ", kind: .badgeSystem))
        }

        // If the entire console payload is a JSON object/array, pretty-print it
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           let data = trimmed.data(using: .utf8),
           let jsonObj = try? JSONSerialization.jsonObject(with: data, options: []) {
            if prettyPrint {
                spans.append(StyledLogSpan("\n  ", kind: .plain))
                appendPrettyJSON(jsonObj, indent: 2, into: &spans)
            } else {
                appendCompactJSON(jsonObj, into: &spans)
            }
            return spans
        }

        let baseKind: LogTokenKind
        switch stream {
        case .debugger: baseKind = .plain
        case .target: baseKind = .string
        case .monitor: baseKind = .badgeMonitor
        case .log, .wire:
            let lower = trimmed.lowercased()
            if lower.contains("error") || lower.contains("failed") || lower.contains("timed out") {
                baseKind = .statusError
            } else if lower.contains("warn") {
                baseKind = .statusWarn
            } else {
                baseKind = .dimmed
            }
        }

        appendHighlightedInlineText(trimmed, baseKind: baseKind, into: &spans)
        return spans
    }

    // MARK: - ANSI Terminal Renderer

    public static func renderANSI(
        _ spans: [StyledLogSpan],
        useColor: Bool = LogPrettyFormatter.ansiColorEnabledByDefault
    ) -> String {
        guard useColor else {
            return spans.map(\.text).joined()
        }

        var out = ""
        out.reserveCapacity(spans.reduce(0) { $0 + $1.text.count + 8 })
        for span in spans {
            guard !span.text.isEmpty else { continue }
            if let code = ansiCode(for: span.kind) {
                out.append(code)
                out.append(span.text)
                out.append("\u{1B}[0m")
            } else {
                out.append(span.text)
            }
        }
        return out
    }

    public static func renderPlain(_ spans: [StyledLogSpan]) -> String {
        spans.map(\.text).joined()
    }

    private static func ansiCode(for kind: LogTokenKind) -> String? {
        switch kind {
        case .plain:        return nil
        case .timestamp:    return "\u{1B}[90m"          // bright black / gray
        case .badgeDebugger: return "\u{1B}[1;36m"       // bold cyan
        case .badgeMonitor: return "\u{1B}[1;34m"        // bold blue
        case .badgeTarget:  return "\u{1B}[1;32m"        // bold green
        case .badgeSystem:  return "\u{1B}[1;33m"        // bold yellow
        case .directionOut: return "\u{1B}[1;94m"        // bold bright blue
        case .directionIn:  return "\u{1B}[1;92m"        // bold bright green
        case .directionErr: return "\u{1B}[1;91m"        // bold bright red
        case .prompt:       return "\u{1B}[1;36m"        // bold cyan
        case .command:      return "\u{1B}[1;97m"        // bold bright white
        case .statusOK:     return "\u{1B}[1;32m"        // bold green
        case .statusWarn:   return "\u{1B}[1;33m"        // bold yellow
        case .statusError:  return "\u{1B}[1;91m"        // bold bright red
        case .key:          return "\u{1B}[36m"          // cyan
        case .string:       return "\u{1B}[32m"          // green
        case .number:       return "\u{1B}[35m"          // magenta
        case .address:      return "\u{1B}[93m"          // bright yellow
        case .boolean:      return "\u{1B}[94m"          // bright blue
        case .nullValue:    return "\u{1B}[90m"          // gray
        case .punctuation:  return "\u{1B}[90m"          // gray
        case .dimmed:       return "\u{1B}[2;37m"        // dim white
        }
    }

    // MARK: - Shared JSON Formatting

    public static func appendPrettyJSON(_ value: Any, indent: Int, into spans: inout [StyledLogSpan]) {
        let pad = String(repeating: " ", count: indent)
        let innerPad = String(repeating: " ", count: indent + 2)

        if value is NSNull {
            spans.append(StyledLogSpan("null", kind: .nullValue))
            return
        }

        if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                let b = num.boolValue
                spans.append(StyledLogSpan(b ? "true" : "false", kind: b ? .boolean : .statusWarn))
            } else {
                spans.append(StyledLogSpan(num.stringValue, kind: .number))
            }
            return
        }

        if let str = value as? String {
            let escaped = escapeJSONString(str)
            let kind: LogTokenKind = isHexAddressString(str) ? .address : .string
            spans.append(StyledLogSpan("\"\(escaped)\"", kind: kind))
            return
        }

        if let arr = value as? [Any] {
            if arr.isEmpty {
                spans.append(StyledLogSpan("[]", kind: .punctuation))
                return
            }
            spans.append(StyledLogSpan("[\n", kind: .punctuation))
            for (idx, elem) in arr.enumerated() {
                spans.append(StyledLogSpan(innerPad, kind: .plain))
                appendPrettyJSON(elem, indent: indent + 2, into: &spans)
                if idx < arr.count - 1 {
                    spans.append(StyledLogSpan(",", kind: .punctuation))
                }
                spans.append(StyledLogSpan("\n", kind: .plain))
            }
            spans.append(StyledLogSpan("\(pad)]", kind: .punctuation))
            return
        }

        if let dict = value as? [String: Any] {
            if dict.isEmpty {
                spans.append(StyledLogSpan("{}", kind: .punctuation))
                return
            }
            let sortedKeys = dict.keys.sorted()
            spans.append(StyledLogSpan("{\n", kind: .punctuation))
            for (idx, key) in sortedKeys.enumerated() {
                spans.append(StyledLogSpan(innerPad, kind: .plain))
                spans.append(StyledLogSpan("\"\(escapeJSONString(key))\"", kind: .key))
                spans.append(StyledLogSpan(": ", kind: .punctuation))
                if let val = dict[key] {
                    appendPrettyJSON(val, indent: indent + 2, into: &spans)
                } else {
                    spans.append(StyledLogSpan("null", kind: .nullValue))
                }
                if idx < sortedKeys.count - 1 {
                    spans.append(StyledLogSpan(",", kind: .punctuation))
                }
                spans.append(StyledLogSpan("\n", kind: .plain))
            }
            spans.append(StyledLogSpan("\(pad)}", kind: .punctuation))
            return
        }

        spans.append(StyledLogSpan(String(describing: value), kind: .plain))
    }

    public static func appendCompactJSON(_ value: Any, into spans: inout [StyledLogSpan]) {
        if value is NSNull {
            spans.append(StyledLogSpan("null", kind: .nullValue))
        } else if let num = value as? NSNumber {
            if CFGetTypeID(num) == CFBooleanGetTypeID() {
                spans.append(StyledLogSpan(num.boolValue ? "true" : "false", kind: .boolean))
            } else {
                spans.append(StyledLogSpan(num.stringValue, kind: .number))
            }
        } else if let str = value as? String {
            let kind: LogTokenKind = isHexAddressString(str) ? .address : .string
            spans.append(StyledLogSpan("\"\(escapeJSONString(str))\"", kind: kind))
        } else if let arr = value as? [Any] {
            spans.append(StyledLogSpan("[", kind: .punctuation))
            for (idx, elem) in arr.enumerated() {
                if idx > 0 { spans.append(StyledLogSpan(", ", kind: .punctuation)) }
                appendCompactJSON(elem, into: &spans)
            }
            spans.append(StyledLogSpan("]", kind: .punctuation))
        } else if let dict = value as? [String: Any] {
            spans.append(StyledLogSpan("{", kind: .punctuation))
            for (idx, key) in dict.keys.sorted().enumerated() {
                if idx > 0 { spans.append(StyledLogSpan(", ", kind: .punctuation)) }
                spans.append(StyledLogSpan("\"\(escapeJSONString(key))\"", kind: .key))
                spans.append(StyledLogSpan(": ", kind: .punctuation))
                if let val = dict[key] {
                    appendCompactJSON(val, into: &spans)
                }
            }
            spans.append(StyledLogSpan("}", kind: .punctuation))
        }
    }

    // MARK: - Inline Console Highlighter

    public static func appendHighlightedInlineText(
        _ text: String,
        baseKind: LogTokenKind,
        into spans: inout [StyledLogSpan]
    ) {
        let chars = Array(text)
        var i = 0
        var buffer = ""

        func flushBuffer() {
            if !buffer.isEmpty {
                spans.append(StyledLogSpan(buffer, kind: baseKind))
                buffer.removeAll(keepingCapacity: true)
            }
        }

        outer: while i < chars.count {
            let ch = chars[i]

            // Prompts: (gdb), (lldb), (qemu)
            if ch == "(" {
                let tail = String(chars[i..<min(chars.count, i + 7)])
                for p in ["(gdb)", "(lldb)", "(qemu)"] {
                    if tail.hasPrefix(p) {
                        flushBuffer()
                        spans.append(StyledLogSpan(p, kind: .prompt))
                        i += p.count
                        continue outer
                    }
                }
            }

            // Quoted string
            if ch == "\"" {
                flushBuffer()
                var str = "\""
                i += 1
                while i < chars.count {
                    let c = chars[i]
                    str.append(c)
                    if c == "\\" && i + 1 < chars.count {
                        i += 1
                        str.append(chars[i])
                        i += 1
                        continue
                    }
                    i += 1
                    if c == "\"" { break }
                }
                spans.append(StyledLogSpan(str, kind: .string))
                continue
            }

            // Hex address literal: 0x...
            if ch == "0", i + 2 < chars.count, (chars[i + 1] == "x" || chars[i + 1] == "X"), chars[i + 2].isHexDigit {
                let prevIsWord = i > 0 && (chars[i - 1].isLetter || chars[i - 1].isNumber || chars[i - 1] == "_")
                if !prevIsWord {
                    flushBuffer()
                    let start = i
                    i += 2
                    while i < chars.count, chars[i].isHexDigit {
                        i += 1
                    }
                    spans.append(StyledLogSpan(String(chars[start..<i]), kind: .address))
                    continue
                }
            }

            // CLI flag (e.g. -s, --all)
            if ch == "-", i + 1 < chars.count, (chars[i + 1].isLetter || chars[i + 1] == "-") {
                let prevIsSpace = (i == 0 || chars[i - 1].isWhitespace)
                if prevIsSpace {
                    flushBuffer()
                    let start = i
                    while i < chars.count, !chars[i].isWhitespace {
                        i += 1
                    }
                    spans.append(StyledLogSpan(String(chars[start..<i]), kind: .key))
                    continue
                }
            }

            // Register prefix ($rax, $pc, $sp)
            if ch == "$", i + 1 < chars.count, (chars[i + 1].isLetter || chars[i + 1] == "_") {
                flushBuffer()
                let start = i
                i += 1
                while i < chars.count, (chars[i].isLetter || chars[i].isNumber || chars[i] == "_") {
                    i += 1
                }
                spans.append(StyledLogSpan(String(chars[start..<i]), kind: .key))
                continue
            }

            // Word tokens (error/warning keywords, key=value)
            if ch.isLetter || ch == "_" {
                let start = i
                while i < chars.count, (chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == "-") {
                    i += 1
                }
                let word = String(chars[start..<i])
                let lower = word.lowercased()

                if i < chars.count && chars[i] == "=" {
                    flushBuffer()
                    spans.append(StyledLogSpan(word, kind: .key))
                    spans.append(StyledLogSpan("=", kind: .punctuation))
                    i += 1
                    continue
                }

                if ["error", "failed", "fatal", "sigsegv", "sigabrt", "sigbus", "sigill"].contains(lower) {
                    flushBuffer()
                    spans.append(StyledLogSpan(word, kind: .statusError))
                    continue
                }
                if ["warning", "warn", "sigtrap", "sigint", "stopped", "breakpoint"].contains(lower) {
                    flushBuffer()
                    spans.append(StyledLogSpan(word, kind: .statusWarn))
                    continue
                }
                if ["connected", "loaded", "ok", "running"].contains(lower) {
                    flushBuffer()
                    spans.append(StyledLogSpan(word, kind: .statusOK))
                    continue
                }

                buffer.append(word)
                continue
            }

            buffer.append(ch)
            i += 1
        }

        flushBuffer()
    }

    // MARK: - String Helpers

    public static func directionKind(_ direction: String) -> LogTokenKind {
        switch direction {
        case ">>>": return .directionOut
        case "<<<": return .directionIn
        default:    return .directionErr
        }
    }

    public static func isHexAddressString(_ s: String) -> Bool {
        guard s.count >= 3, (s.hasPrefix("0x") || s.hasPrefix("0X")) else { return false }
        return s.dropFirst(2).allSatisfy(\.isHexDigit)
    }

    private static func escapeJSONString(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for ch in s {
            switch ch {
            case "\"": out.append("\\\"")
            case "\\": out.append("\\\\")
            case "\n": out.append("\\n")
            case "\r": out.append("\\r")
            case "\t": out.append("\\t")
            default:   out.append(ch)
            }
        }
        return out
    }
}
