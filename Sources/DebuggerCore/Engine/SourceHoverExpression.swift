import Foundation

/// Extracts the C/C++ expression under the mouse cursor in a source line for hover evaluation.
///
/// Hovering a member resolves the whole access chain up to (and including) the hovered identifier,
/// e.g. hovering `count` in `ctx->stats.count++` yields `ctx->stats.count`, while hovering `ctx` yields `ctx`.
public enum SourceHoverExpression {
    public struct Match: Equatable, Sendable {
        /// Expression to send to the debugger.
        public let expression: String
        /// UTF-16 range of the hovered identifier within the line (used to anchor the hover bubble).
        public let range: NSRange

        public init(expression: String, range: NSRange) {
            self.expression = expression
            self.range = range
        }
    }

    /// C/C++ keywords and type names that never make sense to evaluate.
    public static let reservedWords: Set<String> = [
        "auto", "break", "case", "char", "const", "continue", "default", "do", "double", "else", "enum",
        "extern", "float", "for", "goto", "if", "inline", "int", "long", "register", "restrict", "return",
        "short", "signed", "sizeof", "static", "struct", "switch", "typedef", "union", "unsigned", "void",
        "volatile", "while", "bool", "true", "false", "NULL", "nullptr", "asm", "__asm__", "class",
        "public", "private", "protected", "new", "delete", "template", "typename", "namespace", "using",
        "virtual", "override", "constexpr", "noexcept", "static_cast", "reinterpret_cast", "const_cast",
        "dynamic_cast", "_Bool", "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int8_t",
        "int16_t", "int32_t", "int64_t", "size_t", "ssize_t", "uintptr_t", "intptr_t", "ptrdiff_t"
    ]

    public static func match(in line: String, atUTF16Offset offset: Int) -> Match? {
        let chars = Array(line.utf16)
        guard offset >= 0, offset < chars.count, isIdentChar(chars[offset]) else { return nil }

        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("#") { return nil }
        if isInsideCommentOrString(chars, offset: offset) { return nil }

        // Bounds of the hovered identifier.
        var start = offset
        while start > 0, isIdentChar(chars[start - 1]) { start -= 1 }
        var end = offset + 1
        while end < chars.count, isIdentChar(chars[end]) { end += 1 }

        let ident = String(utf16CodeUnits: Array(chars[start..<end]), count: end - start)
        guard let first = ident.unicodeScalars.first, !CharacterSet.decimalDigits.contains(first) else { return nil }
        guard !reservedWords.contains(ident) else { return nil }

        // Skip function names (identifier immediately followed by "(").
        var look = end
        while look < chars.count, chars[look] == 0x20 || chars[look] == 0x09 { look += 1 }
        if look < chars.count, chars[look] == 0x28 /* ( */ { return nil }

        // Walk left through `.` / `->` member access chains.
        var exprStart = start
        while true {
            var p = exprStart
            while p > 0, chars[p - 1] == 0x20 || chars[p - 1] == 0x09 { p -= 1 }
            if p >= 1, chars[p - 1] == 0x2E /* . */ {
                p -= 1
            } else if p >= 2, chars[p - 1] == 0x3E /* > */, chars[p - 2] == 0x2D /* - */ {
                p -= 2
            } else {
                break
            }
            while p > 0, chars[p - 1] == 0x20 || chars[p - 1] == 0x09 { p -= 1 }
            // Allow a closing bracket/paren segment like `arr[i].x` or `(*p).x`.
            if p > 0, chars[p - 1] == 0x5D /* ] */ || chars[p - 1] == 0x29 /* ) */ {
                guard let open = matchingOpen(chars, closeIndex: p - 1) else { break }
                p = open
                while p > 0, isIdentChar(chars[p - 1]) { p -= 1 }
                exprStart = p
                continue
            }
            var q = p
            while q > 0, isIdentChar(chars[q - 1]) { q -= 1 }
            guard q < p else { break }
            exprStart = q
        }

        let exprUnits = Array(chars[exprStart..<end])
        let expression = String(utf16CodeUnits: exprUnits, count: exprUnits.count)
            .trimmingCharacters(in: .whitespaces)
        guard !expression.isEmpty else { return nil }
        return Match(expression: expression, range: NSRange(location: start, length: end - start))
    }

    private static func isIdentChar(_ c: UInt16) -> Bool {
        (c >= 0x30 && c <= 0x39) || (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
    }

    private static func matchingOpen(_ chars: [UInt16], closeIndex: Int) -> Int? {
        let close = chars[closeIndex]
        let open: UInt16 = close == 0x5D ? 0x5B : 0x28
        var depth = 0
        var i = closeIndex
        while i >= 0 {
            if chars[i] == close { depth += 1 }
            if chars[i] == open {
                depth -= 1
                if depth == 0 { return i }
            }
            i -= 1
        }
        return nil
    }

    /// Simple single-line scan for `//`, `/* */`, and string/char literals before `offset`.
    private static func isInsideCommentOrString(_ chars: [UInt16], offset: Int) -> Bool {
        var inString: UInt16? = nil
        var inBlock = false
        var i = 0
        while i < offset {
            let c = chars[i]
            let next: UInt16? = i + 1 < chars.count ? chars[i + 1] : nil
            if inBlock {
                if c == 0x2A, next == 0x2F { inBlock = false; i += 2; continue }
            } else if let quote = inString {
                if c == 0x5C { i += 2; continue } // escape
                if c == quote { inString = nil }
            } else {
                if c == 0x2F, next == 0x2F { return true }
                if c == 0x2F, next == 0x2A { inBlock = true; i += 2; continue }
                if c == 0x22 || c == 0x27 { inString = c }
            }
            i += 1
        }
        return inBlock || inString != nil
    }
}
