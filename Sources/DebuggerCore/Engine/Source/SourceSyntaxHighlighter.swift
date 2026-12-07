import Foundation

/// Semantic token categories produced by `SourceSyntaxHighlighter`, decoupled from any UI framework.
public enum SyntaxTokenKind: Hashable, Sendable {
    case plain
    case keyword
    case type
    case string
    case number
    case comment
    case preprocessor
    case attribute
    case functionCall
}

/// A UTF-16 range within a single source line tagged with a `SyntaxTokenKind`.
public struct SyntaxToken: Equatable, Hashable, Sendable {
    public let kind: SyntaxTokenKind
    public let range: NSRange

    public init(kind: SyntaxTokenKind, range: NSRange) {
        self.kind = kind
        self.range = range
    }
}

/// Fast, UI-independent single-pass syntax tokenizer supporting C, C++, Rust, Go, Swift, Java, Python, and Assembly.
public enum SourceSyntaxHighlighter {
    public static func tokenize(line: String, language: SourceLanguage) -> [SyntaxToken] {
        let chars = Array(line.utf16)
        let n = chars.count
        guard n > 0 else { return [] }

        let spec = language.spec
        var tokens: [SyntaxToken] = []

        // Preprocessor lines (e.g. `#include`, `#define`, `#if` in C/C++/Swift)
        if spec.supportsHashPreprocessor {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("#") {
                return [SyntaxToken(kind: .preprocessor, range: NSRange(location: 0, length: n))]
            }
        }

        var i = 0
        while i < n {
            let c = chars[i]
            let next: UInt16 = (i + 1 < n) ? chars[i + 1] : 0

            // Line comments (`//`, `#` in Python/Asm, `;` in Asm)
            if matchesLineComment(chars, at: i, prefixes: spec.lineCommentPrefixes) {
                tokens.append(SyntaxToken(kind: .comment, range: NSRange(location: i, length: n - i)))
                break
            }

            // Block comments (`/* ... */`)
            if spec.supportsBlockComments && c == 0x2F && next == 0x2A {
                let start = i
                i += 2
                while i + 1 < n && !(chars[i] == 0x2A && chars[i + 1] == 0x2F) {
                    i += 1
                }
                i = min(n, i + 2)
                tokens.append(SyntaxToken(kind: .comment, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Rust attributes (`#[derive(...)]` or `#![allow(...)]`)
            if spec.supportsRustAttributes && c == 0x23 /* # */ {
                let isAttr = next == 0x5B /* [ */ || (next == 0x21 /* ! */ && i + 2 < n && chars[i + 2] == 0x5B)
                if isAttr {
                    let start = i
                    var depth = 0
                    while i < n {
                        if chars[i] == 0x5B { depth += 1 }
                        else if chars[i] == 0x5D {
                            depth -= 1
                            i += 1
                            if depth == 0 { break }
                            continue
                        }
                        i += 1
                    }
                    tokens.append(SyntaxToken(kind: .attribute, range: NSRange(location: start, length: i - start)))
                    continue
                }
            }

            // `@Annotation` / `@MainActor` / `@decorator`
            if spec.supportsAtAnnotations && c == 0x40 /* @ */ && isIdentStart(next) {
                let start = i
                i += 1
                while i < n && isIdentPart(chars[i]) { i += 1 }
                tokens.append(SyntaxToken(kind: .attribute, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Go raw backtick strings `` `...` ``
            if spec.supportsBacktickStrings && c == 0x60 /* ` */ {
                let start = i
                i += 1
                while i < n && chars[i] != 0x60 { i += 1 }
                if i < n { i += 1 }
                tokens.append(SyntaxToken(kind: .string, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Double-quoted strings `"..."`
            if c == 0x22 {
                let start = i
                i += 1
                while i < n {
                    if chars[i] == 0x5C { i += 2; continue }
                    if chars[i] == 0x22 { i += 1; break }
                    i += 1
                }
                tokens.append(SyntaxToken(kind: .string, range: NSRange(location: start, length: min(n, i) - start)))
                continue
            }

            // Single-quoted char/string literals vs Rust lifetimes (`'a`, `'static`)
            if c == 0x27 {
                if spec.supportsRustLifetimes && isRustLifetime(chars, at: i) {
                    let start = i
                    i += 1
                    while i < n && isIdentPart(chars[i]) { i += 1 }
                    tokens.append(SyntaxToken(kind: .attribute, range: NSRange(location: start, length: i - start)))
                    continue
                }
                let start = i
                i += 1
                while i < n {
                    if chars[i] == 0x5C { i += 2; continue }
                    if chars[i] == 0x27 { i += 1; break }
                    i += 1
                }
                tokens.append(SyntaxToken(kind: .string, range: NSRange(location: start, length: min(n, i) - start)))
                continue
            }

            // Numeric literals (hex, binary, decimal, float, underscore separators)
            if isDigit(c) {
                let start = i
                i += 1
                while i < n {
                    let ch = chars[i]
                    if isIdentPart(ch) || ch == 0x2E { i += 1 } else { break }
                }
                tokens.append(SyntaxToken(kind: .number, range: NSRange(location: start, length: i - start)))
                continue
            }

            // Identifiers, keywords, types, and function calls
            if isIdentStart(c) {
                let start = i
                i += 1
                while i < n && isIdentPart(chars[i]) { i += 1 }
                let len = i - start
                let word = String(utf16CodeUnits: Array(chars[start..<i]), count: len)
                if spec.controlKeywords.contains(word) {
                    tokens.append(SyntaxToken(kind: .keyword, range: NSRange(location: start, length: len)))
                } else if spec.typeKeywords.contains(word) {
                    tokens.append(SyntaxToken(kind: .type, range: NSRange(location: start, length: len)))
                } else {
                    var look = i
                    while look < n && (chars[look] == 0x20 || chars[look] == 0x09) { look += 1 }
                    if look < n && chars[look] == 0x28 /* ( */ {
                        tokens.append(SyntaxToken(kind: .functionCall, range: NSRange(location: start, length: len)))
                    }
                }
                continue
            }

            i += 1
        }

        return tokens
    }

    private static func matchesLineComment(_ chars: [UInt16], at index: Int, prefixes: [String]) -> Bool {
        for prefix in prefixes {
            let units = Array(prefix.utf16)
            guard index + units.count <= chars.count else { continue }
            var matched = true
            for k in 0..<units.count where chars[index + k] != units[k] {
                matched = false
                break
            }
            if matched { return true }
        }
        return false
    }

    /// Distinguishes Rust lifetimes like `'a` or `'static` from char literals like `'x'` or `'\n'`.
    private static func isRustLifetime(_ chars: [UInt16], at quoteIndex: Int) -> Bool {
        let n = chars.count
        guard quoteIndex + 1 < n, isIdentStart(chars[quoteIndex + 1]) else { return false }
        // If there is a closing `'` right after a single character (e.g. `'a'`), it's a char literal.
        if quoteIndex + 2 < n && chars[quoteIndex + 2] == 0x27 {
            return false
        }
        return true
    }

    private static func isIdentStart(_ c: UInt16) -> Bool {
        (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x5F
    }

    private static func isIdentPart(_ c: UInt16) -> Bool {
        isIdentStart(c) || (c >= 0x30 && c <= 0x39)
    }

    private static func isDigit(_ c: UInt16) -> Bool {
        c >= 0x30 && c <= 0x39
    }
}
