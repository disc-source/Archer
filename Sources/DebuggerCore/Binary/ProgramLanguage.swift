import Foundation

/// The language a program was mostly written in, as far as its symbol names tell. (Not
/// `SourceLanguage`, which picks syntax highlighting for a source file by its extension.)
public enum ProgramLanguage: String, Hashable, Sendable, CaseIterable {
    case c
    case cpp
    case objectiveC
    case swift
    case rust
    case go

    public var displayName: String {
        switch self {
        case .c: "C"
        case .cpp: "C++"
        case .objectiveC: "Objective-C"
        case .swift: "Swift"
        case .rust: "Rust"
        case .go: "Go"
        }
    }

    /// Where the program's own code starts, most specific first, in the form a "Run to"
    /// setting takes: function names, or `/regex/` matched against demangled names.
    ///
    /// Rust and Go put a runtime between the C `main` and the program: Rust's `main` is a
    /// generated shim into std's `lang_start`, which calls the crate root's `main`; Go's
    /// runtime calls `main.main`.
    public var entryFunctions: [String] {
        switch self {
        case .rust: ["/^[A-Za-z_][A-Za-z0-9_]*::main$/", "main"]
        case .go: ["main.main", "main"]
        case .c, .cpp, .objectiveC, .swift: ["main"]
        }
    }

    /// Guesses the language from a symbol string table (NUL-separated names, defined and
    /// imported). Runtimes are checked before the languages they are built on: a Swift or Rust
    /// program also has C symbols, Swift ones Objective-C ones. Nil when the table is empty.
    public static func detect(stringTable: Data) -> ProgramLanguage? {
        guard stringTable.contains(where: { $0 != 0 }) else { return nil }
        func has(_ marker: String) -> Bool { stringTable.range(of: Data(marker.utf8)) != nil }

        if has("runtime.goexit") || has("runtime.main") { return .go }
        // `10lang_start` is std::rt::lang_start in both the legacy and v0 manglings.
        if has("rust_begin_unwind") || has("10lang_start") || has("__rust_alloc") { return .rust }
        // `$s` starts Swift 5 mangled names (`_$s` on Mach-O).
        if has("swift_retain") || has("\0_$s") || has("\0$s") { return .swift }
        if has("objc_msgSend") || has("OBJC_CLASS_$_") { return .objectiveC }
        // Itanium-mangled names: `_Z` on ELF, `__Z` on Mach-O.
        if has("\0_Z") || has("\0__Z") { return .cpp }
        return .c
    }
}
