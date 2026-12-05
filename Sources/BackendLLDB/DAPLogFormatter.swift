import Foundation
import DebuggerCore

/// Pretty-prints and colorizes LLDB/DAP JSON wire traffic and lldb-dap stderr, both on the
/// terminal (`--log-traffic`) and in the console, where `DAPTransport` routes them tagged
/// `[DAP >>>]`, `[DAP <<<]`, `[DAP !!!]` or `[DAP stderr]`.
public struct DAPLogFormatter: WireLogFormatter {
    static let directions = [">>>", "<<<", "!!!"]
    static let stderrTag = "[DAP stderr]"

    public init() {}

    /// Console tag for a wire message in `direction`.
    static func tag(_ direction: String) -> String { "[DAP \(direction)]" }

    public func format(_ line: String, timestamp: Date?, prettyPrint: Bool) -> [StyledLogSpan]? {
        for direction in Self.directions {
            if let body = Self.body(of: line, tag: Self.tag(direction)) {
                return Self.formatWire(direction: direction, payload: body, timestamp: timestamp, prettyPrint: prettyPrint)
            }
        }
        if let body = Self.body(of: line, tag: Self.stderrTag) {
            return Self.formatStderr(body, timestamp: timestamp)
        }
        return nil
    }

    /// Formats an lldb-dap stderr line.
    public static func formatStderr(_ text: String, timestamp: Date? = Date()) -> [StyledLogSpan] {
        LogPrettyFormatter.formatStderr(label: "[LLDB stderr]", text: text, timestamp: timestamp)
    }

    /// Pretty-prints an LLDB/DAP JSON wire message (`>>>`, `<<<`, or `!!!`).
    public static func formatWire(
        direction: String,
        payload: String,
        timestamp: Date? = Date(),
        prettyPrint: Bool = true
    ) -> [StyledLogSpan] {
        let clean = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        var spans = LogPrettyFormatter.wireHeader(badge: "[LLDB/DAP]", direction: direction, timestamp: timestamp)

        if direction == "!!!" {
            spans.append(StyledLogSpan(clean, kind: .statusError))
            return spans
        }

        if let data = clean.data(using: .utf8),
           let jsonObj = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) {
            if let dict = jsonObj as? [String: Any] {
                appendDAPSummaryHeader(dict, into: &spans)
                if prettyPrint {
                    spans.append(StyledLogSpan("\n  ", kind: .plain))
                    LogPrettyFormatter.appendPrettyJSON(dict, indent: 2, into: &spans)
                } else {
                    spans.append(StyledLogSpan("  ", kind: .plain))
                    LogPrettyFormatter.appendCompactJSON(dict, into: &spans)
                }
            } else {
                if prettyPrint {
                    spans.append(StyledLogSpan("\n  ", kind: .plain))
                    LogPrettyFormatter.appendPrettyJSON(jsonObj, indent: 2, into: &spans)
                } else {
                    LogPrettyFormatter.appendCompactJSON(jsonObj, into: &spans)
                }
            }
            return spans
        }

        LogPrettyFormatter.appendHighlightedInlineText(clean, baseKind: .plain, into: &spans)
        return spans
    }

    private static func appendDAPSummaryHeader(_ dict: [String: Any], into spans: inout [StyledLogSpan]) {
        let type = (dict["type"] as? String) ?? ""
        let seq = (dict["request_seq"] as? Int) ?? (dict["seq"] as? Int)

        switch type {
        case "request":
            let cmd = (dict["command"] as? String) ?? "request"
            spans.append(StyledLogSpan("req", kind: .dimmed))
            if let seq {
                spans.append(StyledLogSpan(" #\(seq)", kind: .number))
            }
            spans.append(StyledLogSpan("  ", kind: .plain))
            spans.append(StyledLogSpan(cmd, kind: .command))

        case "response":
            let cmd = (dict["command"] as? String) ?? "response"
            let ok = (dict["success"] as? Bool) ?? false
            spans.append(StyledLogSpan("res", kind: .dimmed))
            if let seq {
                spans.append(StyledLogSpan(" #\(seq)", kind: .number))
            }
            spans.append(StyledLogSpan("  ", kind: .plain))
            spans.append(StyledLogSpan(cmd, kind: .command))
            spans.append(StyledLogSpan("  ", kind: .plain))
            spans.append(StyledLogSpan(ok ? "OK" : "ERROR", kind: ok ? .statusOK : .statusError))
            if !ok, let msg = dict["message"] as? String, !msg.isEmpty {
                spans.append(StyledLogSpan(" (\(msg))", kind: .statusError))
            }

        case "event":
            let name = (dict["event"] as? String) ?? "event"
            spans.append(StyledLogSpan("evt", kind: .dimmed))
            spans.append(StyledLogSpan("  ", kind: .plain))
            let evtKind: LogTokenKind = (name == "stopped" || name == "exited" || name == "terminated")
                ? .statusWarn
                : .command
            spans.append(StyledLogSpan(name, kind: evtKind))
            if let body = dict["body"] as? [String: Any],
               let reason = body["reason"] as? String, !reason.isEmpty {
                spans.append(StyledLogSpan(" (", kind: .punctuation))
                spans.append(StyledLogSpan("reason", kind: .key))
                spans.append(StyledLogSpan(": ", kind: .punctuation))
                spans.append(StyledLogSpan(reason, kind: .string))
                spans.append(StyledLogSpan(")", kind: .punctuation))
            }

        default:
            spans.append(StyledLogSpan("json", kind: .dimmed))
        }
    }
}
