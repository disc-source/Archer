import Foundation

/// Recursive-descent parser for the GDB/MI3 wire protocol grammar.
public struct MI3Parser: Sendable {
    public init() {}

    public func parseLine(_ line: String) -> MI3Record {
        let trimmed = line.trimmingCharacters(in: .newlines)
        if trimmed == "(gdb)" || trimmed == "(gdb) " {
            return .prompt
        }
        guard !trimmed.isEmpty else {
            return .rawLine("")
        }

        var cursor = ScannerState(trimmed)
        let token = cursor.readOptionalToken()

        guard let prefix = cursor.peek() else {
            return .rawLine(trimmed)
        }

        switch prefix {
        case "^":
            cursor.advance()
            let cls = cursor.readIdentifier()
            let results = cursor.readTrailingResults()
            return .result(token: token, resultClass: cls, results: results)

        case "*":
            cursor.advance()
            let cls = cursor.readIdentifier()
            let results = cursor.readTrailingResults()
            return .execAsync(token: token, asyncClass: cls, results: results)

        case "+":
            cursor.advance()
            let cls = cursor.readIdentifier()
            let results = cursor.readTrailingResults()
            return .statusAsync(token: token, asyncClass: cls, results: results)

        case "=":
            cursor.advance()
            let cls = cursor.readIdentifier()
            let results = cursor.readTrailingResults()
            return .notifyAsync(token: token, asyncClass: cls, results: results)

        case "~":
            cursor.advance()
            return .consoleStream(cursor.readCString() ?? String(trimmed.dropFirst()))

        case "@":
            cursor.advance()
            return .targetStream(cursor.readCString() ?? String(trimmed.dropFirst()))

        case "&":
            cursor.advance()
            return .logStream(cursor.readCString() ?? String(trimmed.dropFirst()))

        default:
            return .rawLine(trimmed)
        }
    }
}

private struct ScannerState {
    private let bytes: [UInt8]
    private var idx: Int = 0

    init(_ string: String) {
        self.bytes = Array(string.utf8)
    }

    var isAtEnd: Bool { idx >= bytes.count }

    func peek() -> Character? {
        guard idx < bytes.count else { return nil }
        return Character(UnicodeScalar(bytes[idx]))
    }

    mutating func advance() {
        if idx < bytes.count { idx += 1 }
    }

    mutating func readOptionalToken() -> UInt64? {
        let start = idx
        while idx < bytes.count, bytes[idx] >= UInt8(ascii: "0"), bytes[idx] <= UInt8(ascii: "9") {
            idx += 1
        }
        guard idx > start else { return nil }
        let str = String(decoding: bytes[start..<idx], as: UTF8.self)
        return UInt64(str)
    }

    mutating func readIdentifier() -> String {
        let start = idx
        while idx < bytes.count {
            let b = bytes[idx]
            let valid = (b >= UInt8(ascii: "a") && b <= UInt8(ascii: "z"))
                || (b >= UInt8(ascii: "A") && b <= UInt8(ascii: "Z"))
                || (b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9"))
                || b == UInt8(ascii: "-")
                || b == UInt8(ascii: "_")
            if !valid { break }
            idx += 1
        }
        return String(decoding: bytes[start..<idx], as: UTF8.self)
    }

    mutating func readTrailingResults() -> [String: MI3Value] {
        var dict: [String: MI3Value] = [:]
        while idx < bytes.count {
            if bytes[idx] == UInt8(ascii: ",") {
                idx += 1
            } else {
                break
            }
            if let (key, val) = readKeyValuePair() {
                dict[key] = val
            } else {
                break
            }
        }
        return dict
    }

    mutating func readKeyValuePair() -> (String, MI3Value)? {
        let key = readIdentifier()
        guard !key.isEmpty, idx < bytes.count, bytes[idx] == UInt8(ascii: "=") else {
            return nil
        }
        idx += 1 // consume '='
        guard let val = readValue() else { return nil }
        return (key, val)
    }

    mutating func readValue() -> MI3Value? {
        guard idx < bytes.count else { return nil }
        switch bytes[idx] {
        case UInt8(ascii: "\""):
            return readCString().map { .string($0) }
        case UInt8(ascii: "{"):
            return .tuple(readTuple())
        case UInt8(ascii: "["):
            return readList()
        default:
            return nil
        }
    }

    mutating func readTuple() -> [String: MI3Value] {
        guard idx < bytes.count, bytes[idx] == UInt8(ascii: "{") else { return [:] }
        idx += 1
        var dict: [String: MI3Value] = [:]
        while idx < bytes.count {
            if bytes[idx] == UInt8(ascii: "}") {
                idx += 1
                break
            }
            if let (k, v) = readKeyValuePair() {
                dict[k] = v
            } else {
                // Skip unexpected byte to prevent infinite loop
                idx += 1
            }
            if idx < bytes.count, bytes[idx] == UInt8(ascii: ",") {
                idx += 1
            }
        }
        return dict
    }

    mutating func readList() -> MI3Value {
        guard idx < bytes.count, bytes[idx] == UInt8(ascii: "[") else { return .list([]) }
        idx += 1
        if idx < bytes.count, bytes[idx] == UInt8(ascii: "]") {
            idx += 1
            return .list([])
        }

        var plainItems: [MI3Value] = []
        var namedItems: [(String, MI3Value)] = []
        var hasNamed = false
        var hasPlain = false

        while idx < bytes.count {
            if bytes[idx] == UInt8(ascii: "]") {
                idx += 1
                break
            }
            let b = bytes[idx]
            if b == UInt8(ascii: "\"") || b == UInt8(ascii: "{") || b == UInt8(ascii: "[") {
                if let val = readValue() {
                    hasPlain = true
                    plainItems.append(val)
                    namedItems.append(("", val))
                } else {
                    idx += 1
                }
            } else {
                if let pair = readKeyValuePair() {
                    hasNamed = true
                    namedItems.append(pair)
                    plainItems.append(.tuple([pair.0: pair.1]))
                } else {
                    idx += 1
                }
            }
            if idx < bytes.count, bytes[idx] == UInt8(ascii: ",") {
                idx += 1
            }
        }

        if hasNamed && !hasPlain {
            return .namedList(namedItems)
        } else if hasNamed && hasPlain {
            // Preserve both unnamed tuples and named entries (e.g. mixed asm_insns)
            return .namedList(namedItems)
        } else {
            return .list(plainItems)
        }
    }

    mutating func readCString() -> String? {
        guard idx < bytes.count, bytes[idx] == UInt8(ascii: "\"") else { return nil }
        idx += 1
        var output: [UInt8] = []
        while idx < bytes.count {
            let b = bytes[idx]
            idx += 1
            if b == UInt8(ascii: "\"") {
                return String(decoding: output, as: UTF8.self)
            }
            if b == UInt8(ascii: "\\"), idx < bytes.count {
                let esc = bytes[idx]
                idx += 1
                switch esc {
                case UInt8(ascii: "n"): output.append(UInt8(ascii: "\n"))
                case UInt8(ascii: "r"): output.append(UInt8(ascii: "\r"))
                case UInt8(ascii: "t"): output.append(UInt8(ascii: "\t"))
                case UInt8(ascii: "\""): output.append(UInt8(ascii: "\""))
                case UInt8(ascii: "\\"): output.append(UInt8(ascii: "\\"))
                case UInt8(ascii: "0")...UInt8(ascii: "7"):
                    // Octal escape sequence (\033 etc.)
                    var octVal = Int(esc - UInt8(ascii: "0"))
                    var digits = 1
                    while digits < 3, idx < bytes.count,
                          bytes[idx] >= UInt8(ascii: "0"), bytes[idx] <= UInt8(ascii: "7") {
                        octVal = (octVal << 3) | Int(bytes[idx] - UInt8(ascii: "0"))
                        idx += 1
                        digits += 1
                    }
                    output.append(UInt8(truncatingIfNeeded: octVal))
                default:
                    output.append(esc)
                }
            } else {
                output.append(b)
            }
        }
        return String(decoding: output, as: UTF8.self)
    }
}
