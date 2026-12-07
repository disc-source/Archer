import Foundation

/// Programming language classification used by decoupled `DebuggerCore` syntax highlighting
/// and hover expression extraction.
public enum SourceLanguage: String, CaseIterable, Hashable, Codable, Sendable {
    case c
    case cpp
    case rust
    case go
    case swift
    case java
    case python
    case assembly
    case unknown

    public var displayName: String {
        switch self {
        case .c: return "C"
        case .cpp: return "C++"
        case .rust: return "Rust"
        case .go: return "Go"
        case .swift: return "Swift"
        case .java: return "Java"
        case .python: return "Python"
        case .assembly: return "Assembly"
        case .unknown: return "Plain Text"
        }
    }

    public static func detect(fromPath path: String) -> SourceLanguage {
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "c", "h":
            return .c
        case "cc", "cpp", "cxx", "c++", "hpp", "hh", "hxx", "h++", "m", "mm":
            return .cpp
        case "rs":
            return .rust
        case "go":
            return .go
        case "swift":
            return .swift
        case "java", "kt":
            return .java
        case "py", "pyi":
            return .python
        case "s", "asm":
            return .assembly
        default:
            return .unknown
        }
    }

    public var spec: SourceLanguageSpec {
        SourceLanguageSpec.spec(for: self)
    }
}

/// Pure, UI-independent lexical rules and keyword tables for a `SourceLanguage`.
public struct SourceLanguageSpec: Sendable {
    public let language: SourceLanguage
    public let controlKeywords: Set<String>
    public let typeKeywords: Set<String>
    public let lineCommentPrefixes: [String]
    public let supportsBlockComments: Bool
    public let supportsHashPreprocessor: Bool
    public let supportsRustAttributes: Bool
    public let supportsAtAnnotations: Bool
    public let supportsPointerArrow: Bool
    public let supportsScopeOperator: Bool
    public let supportsBacktickStrings: Bool
    public let supportsRustLifetimes: Bool
    /// Identifiers that are keywords/types and should not be evaluated on hover (excludes `self`/`this`).
    public let hoverReservedWords: Set<String>

    public static func spec(for language: SourceLanguage) -> SourceLanguageSpec {
        switch language {
        case .c: return cSpec
        case .cpp: return cppSpec
        case .rust: return rustSpec
        case .go: return goSpec
        case .swift: return swiftSpec
        case .java: return javaSpec
        case .python: return pythonSpec
        case .assembly: return assemblySpec
        case .unknown: return cSpec
        }
    }

    private static func makeReserved(control: Set<String>, types: Set<String>, allowHover: Set<String> = []) -> Set<String> {
        control.union(types).subtracting(allowHover)
    }

    private static let cControl: Set<String> = [
        "auto", "break", "case", "const", "continue", "default", "do", "else", "enum",
        "extern", "for", "goto", "if", "inline", "register", "restrict", "return",
        "sizeof", "static", "struct", "switch", "typedef", "union", "volatile", "while",
        "asm", "__asm__", "_Static_assert", "_Alignof", "_Alignas"
    ]
    private static let cTypes: Set<String> = [
        "void", "bool", "_Bool", "char", "short", "int", "long", "float", "double",
        "signed", "unsigned", "size_t", "ssize_t", "uintptr_t", "intptr_t", "ptrdiff_t",
        "uint8_t", "uint16_t", "uint32_t", "uint64_t", "int8_t", "int16_t", "int32_t", "int64_t",
        "NULL", "true", "false"
    ]

    private static let cSpec = SourceLanguageSpec(
        language: .c,
        controlKeywords: cControl,
        typeKeywords: cTypes,
        lineCommentPrefixes: ["//"],
        supportsBlockComments: true,
        supportsHashPreprocessor: true,
        supportsRustAttributes: false,
        supportsAtAnnotations: false,
        supportsPointerArrow: true,
        supportsScopeOperator: false,
        supportsBacktickStrings: false,
        supportsRustLifetimes: false,
        hoverReservedWords: makeReserved(control: cControl, types: cTypes)
    )

    private static let cppControl: Set<String> = cControl.union([
        "class", "public", "private", "protected", "virtual", "override", "final",
        "namespace", "using", "new", "delete", "template", "typename", "try", "catch",
        "throw", "constexpr", "consteval", "constinit", "noexcept", "explicit", "friend",
        "mutable", "operator", "static_cast", "reinterpret_cast", "const_cast", "dynamic_cast",
        "decltype", "typeid", "co_await", "co_return", "co_yield", "concept", "requires"
    ])
    private static let cppTypes: Set<String> = cTypes.union([
        "nullptr", "this", "wchar_t", "char8_t", "char16_t", "char32_t", "std", "string", "vector"
    ])

    private static let cppSpec = SourceLanguageSpec(
        language: .cpp,
        controlKeywords: cppControl,
        typeKeywords: cppTypes,
        lineCommentPrefixes: ["//"],
        supportsBlockComments: true,
        supportsHashPreprocessor: true,
        supportsRustAttributes: false,
        supportsAtAnnotations: false,
        supportsPointerArrow: true,
        supportsScopeOperator: true,
        supportsBacktickStrings: false,
        supportsRustLifetimes: false,
        hoverReservedWords: makeReserved(control: cppControl, types: cppTypes, allowHover: ["this"])
    )

    private static let rustControl: Set<String> = [
        "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else", "enum",
        "extern", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod", "move",
        "mut", "pub", "ref", "return", "static", "struct", "super", "trait", "type", "unsafe",
        "use", "where", "while", "macro_rules"
    ]
    private static let rustTypes: Set<String> = [
        "bool", "char", "str", "i8", "i16", "i32", "i64", "i128", "isize",
        "u8", "u16", "u32", "u64", "u128", "usize", "f32", "f64",
        "Self", "self", "Option", "Result", "Some", "None", "Ok", "Err",
        "String", "Vec", "Box", "Arc", "Rc", "true", "false"
    ]

    private static let rustSpec = SourceLanguageSpec(
        language: .rust,
        controlKeywords: rustControl,
        typeKeywords: rustTypes,
        lineCommentPrefixes: ["//"],
        supportsBlockComments: true,
        supportsHashPreprocessor: false,
        supportsRustAttributes: true,
        supportsAtAnnotations: false,
        supportsPointerArrow: false,
        supportsScopeOperator: true,
        supportsBacktickStrings: false,
        supportsRustLifetimes: true,
        hoverReservedWords: makeReserved(control: rustControl, types: rustTypes, allowHover: ["self"])
    )

    private static let goControl: Set<String> = [
        "break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough",
        "for", "func", "go", "goto", "if", "import", "interface", "map", "package", "range",
        "return", "select", "struct", "switch", "type", "var"
    ]
    private static let goTypes: Set<String> = [
        "bool", "byte", "complex64", "complex128", "error", "float32", "float64",
        "int", "int8", "int16", "int32", "int64", "rune", "string",
        "uint", "uint8", "uint16", "uint32", "uint64", "uintptr", "any", "comparable",
        "true", "false", "iota", "nil"
    ]

    private static let goSpec = SourceLanguageSpec(
        language: .go,
        controlKeywords: goControl,
        typeKeywords: goTypes,
        lineCommentPrefixes: ["//"],
        supportsBlockComments: true,
        supportsHashPreprocessor: false,
        supportsRustAttributes: false,
        supportsAtAnnotations: false,
        supportsPointerArrow: false,
        supportsScopeOperator: false,
        supportsBacktickStrings: true,
        supportsRustLifetimes: false,
        hoverReservedWords: makeReserved(control: goControl, types: goTypes)
    )

    private static let swiftControl: Set<String> = [
        "actor", "as", "associatedtype", "async", "await", "break", "case", "catch", "class",
        "continue", "default", "defer", "deinit", "do", "else", "enum", "extension", "fallthrough",
        "fileprivate", "for", "func", "guard", "if", "import", "in", "indirect", "init", "inout",
        "internal", "is", "isolated", "let", "mutating", "nonisolated", "open", "operator",
        "override", "private", "protocol", "public", "repeat", "rethrows", "return", "some",
        "static", "struct", "subscript", "switch", "throw", "throws", "try", "typealias", "var",
        "weak", "where", "while"
    ]
    private static let swiftTypes: Set<String> = [
        "Any", "AnyObject", "Bool", "Character", "Data", "Double", "Float", "Int", "Int8", "Int16",
        "Int32", "Int64", "Optional", "Result", "Self", "self", "String", "UInt", "UInt8", "UInt16",
        "UInt32", "UInt64", "Void", "true", "false", "nil"
    ]

    private static let swiftSpec = SourceLanguageSpec(
        language: .swift,
        controlKeywords: swiftControl,
        typeKeywords: swiftTypes,
        lineCommentPrefixes: ["//"],
        supportsBlockComments: true,
        supportsHashPreprocessor: true,
        supportsRustAttributes: false,
        supportsAtAnnotations: true,
        supportsPointerArrow: false,
        supportsScopeOperator: false,
        supportsBacktickStrings: false,
        supportsRustLifetimes: false,
        hoverReservedWords: makeReserved(control: swiftControl, types: swiftTypes, allowHover: ["self"])
    )

    private static let javaControl: Set<String> = [
        "abstract", "assert", "break", "case", "catch", "class", "continue", "default", "do",
        "else", "enum", "extends", "final", "finally", "for", "if", "implements", "import",
        "instanceof", "interface", "native", "new", "package", "private", "protected", "public",
        "record", "return", "sealed", "static", "strictfp", "super", "switch", "synchronized",
        "throw", "throws", "transient", "try", "volatile", "while", "yield"
    ]
    private static let javaTypes: Set<String> = [
        "boolean", "byte", "char", "double", "float", "int", "long", "short", "void", "var",
        "String", "Object", "Integer", "Long", "Boolean", "List", "Map", "Set",
        "this", "true", "false", "null"
    ]

    private static let javaSpec = SourceLanguageSpec(
        language: .java,
        controlKeywords: javaControl,
        typeKeywords: javaTypes,
        lineCommentPrefixes: ["//"],
        supportsBlockComments: true,
        supportsHashPreprocessor: false,
        supportsRustAttributes: false,
        supportsAtAnnotations: true,
        supportsPointerArrow: false,
        supportsScopeOperator: false,
        supportsBacktickStrings: false,
        supportsRustLifetimes: false,
        hoverReservedWords: makeReserved(control: javaControl, types: javaTypes, allowHover: ["this"])
    )

    private static let pythonControl: Set<String> = [
        "and", "as", "assert", "async", "await", "break", "class", "continue", "def", "del",
        "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in",
        "is", "lambda", "match", "nonlocal", "not", "or", "pass", "raise", "return", "try",
        "while", "with", "yield"
    ]
    private static let pythonTypes: Set<String> = [
        "bool", "bytes", "dict", "float", "int", "list", "object", "set", "str", "tuple",
        "self", "cls", "True", "False", "None"
    ]

    private static let pythonSpec = SourceLanguageSpec(
        language: .python,
        controlKeywords: pythonControl,
        typeKeywords: pythonTypes,
        lineCommentPrefixes: ["#"],
        supportsBlockComments: false,
        supportsHashPreprocessor: false,
        supportsRustAttributes: false,
        supportsAtAnnotations: true,
        supportsPointerArrow: false,
        supportsScopeOperator: false,
        supportsBacktickStrings: false,
        supportsRustLifetimes: false,
        hoverReservedWords: makeReserved(control: pythonControl, types: pythonTypes, allowHover: ["self", "cls"])
    )

    private static let assemblyControl: Set<String> = [
        "section", "global", "globl", "extern", "align", "balign", "p2align", "text", "data",
        "bss", "rodata", "asciz", "ascii", "byte", "word", "quad", "long", "space", "equ", "macro", "endm"
    ]
    private static let assemblyTypes: Set<String> = []

    private static let assemblySpec = SourceLanguageSpec(
        language: .assembly,
        controlKeywords: assemblyControl,
        typeKeywords: assemblyTypes,
        lineCommentPrefixes: ["//", ";", "#"],
        supportsBlockComments: true,
        supportsHashPreprocessor: false,
        supportsRustAttributes: false,
        supportsAtAnnotations: false,
        supportsPointerArrow: false,
        supportsScopeOperator: false,
        supportsBacktickStrings: false,
        supportsRustLifetimes: false,
        hoverReservedWords: assemblyControl
    )
}
