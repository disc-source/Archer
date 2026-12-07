import Foundation

/// A backend-specific connection setting value, stored in `TargetConnectionConfig.settings`.
public enum ConnectionValue: Hashable, Sendable, Codable {
    case string(String)
    case int(Int)
    case bool(Bool)

    public var string: String? { if case .string(let v) = self { v } else { nil } }
    public var int: Int? { if case .int(let v) = self { v } else { nil } }
    public var bool: Bool? { if case .bool(let v) = self { v } else { nil } }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let v = try? c.decode(Bool.self) { self = .bool(v) }
        else if let v = try? c.decode(Int.self) { self = .int(v) }
        else { self = .string(try c.decode(String.self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        }
    }
}

/// One option of a `.choice` field. Picking it also applies `implies` (e.g. a mock fixture
/// sets the architecture it runs on).
public struct ConnectionChoice: Identifiable, Hashable, Sendable {
    public let value: String
    public let title: String
    public let implies: [String: ConnectionValue]
    /// Short names accepted on the command line; the first is the one usage shows.
    public let aliases: [String]

    public var id: String { value }

    public init(_ value: String, title: String, implies: [String: ConnectionValue] = [:], aliases: [String] = []) {
        self.value = value
        self.title = title
        self.implies = implies
        self.aliases = aliases
    }

    /// The name usage shows for this option.
    public var commandLineName: String { aliases.first ?? value }

    /// Whether `input` names this option: its value, title or an alias, ignoring case.
    public func matches(_ input: String) -> Bool {
        let needle = input.trimmingCharacters(in: .whitespaces).lowercased()
        return ([value, title] + aliases).contains { $0.lowercased() == needle }
    }
}

/// A file or directory path entered as text, with a Browse… panel and optionally a menu of
/// installed candidates found by `detect`.
public struct ConnectionPathSpec: Hashable, Sendable {
    public enum Selection: Hashable, Sendable {
        case file
        case directory
        /// A file or a bundle directory, such as a `.dSYM`.
        case fileOrBundle
    }

    public let selects: Selection
    public let browseTitle: String
    /// Finds candidates (e.g. installed debugger binaries); run when the form shows the field.
    public let detect: (@Sendable () -> [String])?

    public init(selects: Selection = .file, browseTitle: String, detect: (@Sendable () -> [String])? = nil) {
        self.selects = selects
        self.browseTitle = browseTitle
        self.detect = detect
    }

    public static func == (a: Self, b: Self) -> Bool {
        a.selects == b.selects && a.browseTitle == b.browseTitle && (a.detect == nil) == (b.detect == nil)
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(selects)
        hasher.combine(browseTitle)
    }
}

/// Shows a field only while the setting `key` has one of `values`.
public struct ConnectionCondition: Hashable, Sendable {
    public let key: String
    public let values: [ConnectionValue]

    public init(_ key: String, isOneOf values: [ConnectionValue]) {
        self.key = key
        self.values = values
    }
}

/// One backend connection setting: where it is stored, its default, and how the form edits it.
///
/// Backends declare their fields as data on `BackendDescriptor.connectionFields`, and read
/// values back with `TargetConnectionConfig.string(_:)` / `int(_:)` / `bool(_:)`, so the
/// default lives in one place. Keys in `TargetConnectionConfig.CommonKey` map to the config's
/// shared properties instead of `settings`.
public struct ConnectionField: Identifiable, Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case text
        case number
        case toggle
        case choice([ConnectionChoice], segmented: Bool = false)
        case path(ConnectionPathSpec)
    }

    public let key: String
    public let label: String
    public let kind: Kind
    public let defaultValue: ConnectionValue
    public let visibleWhen: ConnectionCondition?
    /// Lays the field out on the same row as the previous one (e.g. host and port).
    public let sharesRow: Bool
    /// The command-line option, without the leading `--` (by default the key in kebab case).
    public let flag: String

    public var id: String { key }

    public init(
        key: String,
        label: String,
        kind: Kind,
        defaultValue: ConnectionValue,
        visibleWhen: ConnectionCondition? = nil,
        sharesRow: Bool = false,
        flag: String? = nil
    ) {
        self.key = key
        self.label = label
        self.kind = kind
        self.defaultValue = defaultValue
        self.visibleWhen = visibleWhen
        self.sharesRow = sharesRow
        self.flag = flag ?? Self.kebabCase(key)
    }

    /// `gdbBinaryPath` → `gdb-binary-path`, `fixtureID` → `fixture-id`.
    static func kebabCase(_ key: String) -> String {
        var out = ""
        var previous: Character?
        for ch in key {
            if ch.isUppercase, let p = previous, p.isLowercase || p.isNumber { out.append("-") }
            out.append(contentsOf: ch.lowercased())
            previous = ch
        }
        return out
    }
}

public extension ConnectionField {
    /// The shared target-architecture picker, listing `architectures`.
    static func architecture(_ architectures: [TargetArchitecture], label: String = "Target Architecture") -> ConnectionField {
        ConnectionField(
            key: TargetConnectionConfig.CommonKey.architecture,
            label: label,
            kind: .choice(architectures.map { ConnectionChoice($0.rawValue, title: $0.displayName, aliases: $0.commandLineNames) }),
            defaultValue: .string(TargetArchitecture.aarch64.rawValue),
            flag: "arch"
        )
    }

    /// The shared Intel / AT&T picker, shown only for x86 targets.
    static var x86DisassemblySyntax: ConnectionField {
        ConnectionField(
            key: TargetConnectionConfig.CommonKey.disassemblySyntax,
            label: "Disassembly Syntax",
            kind: .choice(DisassemblySyntax.allCases.map { ConnectionChoice($0.rawValue, title: $0.displayName, aliases: $0.commandLineNames) },
                          segmented: true),
            defaultValue: .string(DisassemblySyntax.intel.rawValue),
            visibleWhen: ConnectionCondition(
                TargetConnectionConfig.CommonKey.architecture,
                isOneOf: [TargetArchitecture.x86_64, .x86_32, .x86_16].map { .string($0.rawValue) }
            ),
            flag: "syntax"
        )
    }

    /// The shared working-directory path.
    static func workingDirectory(label: String = "Working Directory (optional)") -> ConnectionField {
        ConnectionField(
            key: TargetConnectionConfig.CommonKey.workingDirectory,
            label: label,
            kind: .path(ConnectionPathSpec(selects: .directory, browseTitle: "Select Working Directory")),
            defaultValue: .string(""),
            flag: "cwd"
        )
    }
}

extension TargetArchitecture {
    /// Names accepted on the command line; the first is the one usage shows.
    var commandLineNames: [String] {
        switch self {
        case .aarch64: return ["aarch64", "arm64"]
        case .x86_64: return ["x86_64", "x86-64"]
        case .x86_32: return ["x86_32", "x86-32", "i386"]
        case .x86_16: return ["x86_16", "x86-16", "i8086"]
        case .riscv64: return ["riscv64"]
        case .arm32: return ["arm32", "arm"]
        case .unknown: return ["auto", "unknown"]
        }
    }
}

extension DisassemblySyntax {
    /// Names accepted on the command line; the first is the one usage shows.
    var commandLineNames: [String] {
        switch self {
        case .intel: return ["intel"]
        case .att: return ["att", "at&t"]
        }
    }
}

/// Finds executables, keeping the first occurrence of each path.
public enum ExecutableLocator {
    /// The executable files among `paths`.
    public static func existing(_ paths: [String]) -> [String] {
        var found: [String] = []
        for path in paths where FileManager.default.isExecutableFile(atPath: path) && !found.contains(path) {
            found.append(path)
        }
        return found
    }

    /// Every `name` in every directory of `directories`, directories first.
    public static func existing(names: [String], in directories: [String]) -> [String] {
        existing(directories.flatMap { dir in names.map { "\(dir)/\($0)" } })
    }
}
