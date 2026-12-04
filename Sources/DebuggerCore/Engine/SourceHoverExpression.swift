import Foundation

/// Extracts the variable or member-access expression under the mouse cursor in a source line
/// for hover evaluation across multiple languages (C, C++, Rust, Go, Swift, Java, Python, Assembly).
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

    public static func match(in line: String, atUTF16Offset offset: Int, filePath: String) -> Match? {
        match(in: line, atUTF16Offset: offset, language: SourceLanguage.detect(fromPath: filePath))
    }

    public static func match(
        in line: String,
        atUTF16Offset offset: Int,
        language: SourceLanguage = .c
    ) -> Match? {
        let chars = Array(line.utf16)
        guard offset >= 0, offset < chars.count, isIdentChar(chars[offset]) else { return nil }

        let spec = language.spec

        // Reuse the decoupled syntax tokenizer so comments, strings, backticks, Rust lifetimes,
        // preprocessor directives, attributes, numbers, and function calls are skipped consistently.
        let tokens = SourceSyntaxHighlighter.tokenize(line: line, language: language)
        for token in tokens {
            let start = token.range.location
            let end = start + token.range.length
            if offset >= start && offset < end {
                switch token.kind {
                case .comment, .string, .preprocessor, .attribute, .number, .functionCall:
                    return nil
                case .keyword, .type, .plain:
                    break
                }
            }
        }

        // Bounds of the hovered identifier.
        var start = offset
        while start > 0, isIdentChar(chars[start - 1]) { start -= 1 }
        var end = offset + 1
        while end < chars.count, isIdentChar(chars[end]) { end += 1 }

        let ident = String(utf16CodeUnits: Array(chars[start..<end]), count: end - start)
        guard let first = ident.unicodeScalars.first, !CharacterSet.decimalDigits.contains(first) else { return nil }
        guard !spec.hoverReservedWords.contains(ident) else { return nil }

        // Skip function calls (identifier immediately followed by "(").
        var look = end
        while look < chars.count, chars[look] == 0x20 || chars[look] == 0x09 { look += 1 }
        if look < chars.count, chars[look] == 0x28 /* ( */ { return nil }

        // Walk left through member/scope chains (`.`, `->` for C/C++, `::` for C++/Rust).
        var exprStart = start
        while true {
            var p = exprStart
            while p > 0, chars[p - 1] == 0x20 || chars[p - 1] == 0x09 { p -= 1 }
            if p >= 1, chars[p - 1] == 0x2E /* . */ {
                p -= 1
            } else if spec.supportsPointerArrow, p >= 2, chars[p - 1] == 0x3E /* > */, chars[p - 2] == 0x2D /* - */ {
                p -= 2
            } else if spec.supportsScopeOperator, p >= 2, chars[p - 1] == 0x3A /* : */, chars[p - 2] == 0x3A /* : */ {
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
}
