import Foundation

/// The app's launch options, built from the registered backends' `ConnectionField`s the way the
/// connection form is: every field a backend shows is also a `--flag`, so a new setting needs
/// no command-line code.
///
/// Arguments that don't start with `--` (other than `-h` / `-b`) are left alone, so AppKit's own
/// `-Key value` launch arguments pass through.
public struct ConnectionCommandLine: Sendable {
    public let descriptors: [BackendDescriptor]

    public init(descriptors: [BackendDescriptor]) {
        self.descriptors = descriptors
    }

    /// Launch-only switch (never saved): log the wire traffic between backends and gdb / lldb-dap.
    public static let logTrafficFlag = "--log-traffic"

    /// Launch-only switch (never saved): register the mock backend. The app reads it before
    /// building the backend registry; `parse` accepts it so it isn't an unknown option.
    public static let mockFlag = "--mock"

    /// Target settings every backend accepts; a backend's own field of the same key (e.g. GDB's
    /// architecture list) takes its place.
    public static let sharedFields: [ConnectionField] = [
        .architecture(TargetArchitecture.allCases),
        .x86DisassemblySyntax,
        .workingDirectory(),
    ]

    /// The options `backendID` accepts: its own fields, then the shared ones it doesn't redefine.
    public func fields(for backendID: String) -> [ConnectionField] {
        let own = descriptors.first { $0.id == backendID }?.connectionFields ?? []
        let ownKeys = Set(own.map(\.key))
        return own + Self.sharedFields.filter { !ownKeys.contains($0.key) }
    }

    // MARK: - Parsing

    /// Parses `arguments` (without the executable path). Settings are read against the backend
    /// named by `--backend`, else `defaultBackendID` (the saved one).
    public func parse(_ arguments: [String], defaultBackendID: String) throws -> LaunchOptions {
        var options = LaunchOptions()
        let tokens = arguments.map(Token.init)
        if tokens.contains(where: { $0.name == "-h" || $0.name == "--help" }) {
            options.showHelp = true
            return options
        }

        var i = 0
        func value(for token: Token) throws -> String {
            if let inline = token.inlineValue { return inline }
            guard i + 1 < tokens.count, !tokens[i + 1].name.hasPrefix("--") else {
                throw CommandLineError.missingValue(token.name)
            }
            i += 1
            return tokens[i].raw
        }

        // The backend decides which settings exist, so find it first.
        var pending: [(token: Token, index: Int)] = []
        while i < tokens.count {
            let token = tokens[i]
            if token.raw == Self.logTrafficFlag {
                options.logTraffic = true
            } else if token.raw == Self.mockFlag {
                options.enableMock = true
            } else if token.name == "-b" || token.name == "--backend" {
                options.backendID = try backendID(named: try value(for: token))
            } else if token.name.hasPrefix("--") {
                pending.append((token, i))
            }
            i += 1
        }

        let backend = options.backendID ?? defaultBackendID
        let fields = fields(for: backend)
        for (token, index) in pending {
            i = index
            let (field, negated) = try self.field(named: token.option, in: fields, backend: backend)
            let parsed: ConnectionValue
            if case .toggle = field.kind {
                parsed = .bool(try Self.toggle(token, negated: negated))
            } else {
                if negated { throw CommandLineError.unknownOption(token.name) }
                parsed = try Self.convert(try value(for: token), for: field)
            }
            options.settings.append(LaunchSetting(field: field, value: parsed))
        }
        return options
    }

    private struct Token {
        let raw: String
        /// `--port` of `--port=1234`, or the whole token.
        let name: String
        let inlineValue: String?

        init(_ raw: String) {
            self.raw = raw
            if raw.hasPrefix("--"), let eq = raw.firstIndex(of: "=") {
                name = String(raw[..<eq])
                inlineValue = String(raw[raw.index(after: eq)...])
            } else {
                name = raw
                inlineValue = nil
            }
        }

        var option: String { String(name.dropFirst(2)) }
    }

    /// The registered backend `name` means: its id, or the part before the id's first `-`
    /// (`gdb` for `gdb-mi3`), ignoring case.
    func backendID(named name: String) throws -> String {
        let needle = name.trimmingCharacters(in: .whitespaces).lowercased()
        let ids = descriptors.map(\.id)
        if let exact = ids.first(where: { $0.lowercased() == needle }) { return exact }
        let prefixed = ids.filter { $0.lowercased().hasPrefix(needle + "-") }
        if prefixed.count == 1 { return prefixed[0] }
        throw CommandLineError.unknownBackend(name, known: ids)
    }

    private func field(named option: String, in fields: [ConnectionField], backend: String) throws -> (ConnectionField, negated: Bool) {
        if let field = fields.first(where: { $0.flag == option }) { return (field, false) }
        if option.hasPrefix("no-"), let field = fields.first(where: { $0.flag == option.dropFirst(3) }),
           case .toggle = field.kind {
            return (field, true)
        }
        let owners = descriptors.filter { d in
            d.id != backend && d.connectionFields.contains { field in
                if field.flag == option { return true }
                if case .toggle = field.kind { return "no-\(field.flag)" == option }
                return false
            }
        }.map(\.id)
        if !owners.isEmpty {
            throw CommandLineError.optionNotForBackend("--\(option)", backend: backend, owners: owners)
        }
        throw CommandLineError.unknownOption("--\(option)")
    }

    private static func toggle(_ token: Token, negated: Bool) throws -> Bool {
        guard let raw = token.inlineValue else { return !negated }
        switch raw.lowercased() {
        case "1", "true", "yes", "on": return !negated
        case "0", "false", "no", "off": return negated
        default: throw CommandLineError.invalidValue(token.name, raw, expected: "true or false")
        }
    }

    static func convert(_ raw: String, for field: ConnectionField) throws -> ConnectionValue {
        switch field.kind {
        case .text, .path:
            return .string(raw)
        case .number:
            guard let n = Int(raw.trimmingCharacters(in: .whitespaces)) else {
                throw CommandLineError.invalidValue("--\(field.flag)", raw, expected: "a whole number")
            }
            return .int(n)
        case .toggle:
            return .bool(["1", "true", "yes", "on"].contains(raw.lowercased()))
        case .choice(let choices, _):
            guard let choice = choices.first(where: { $0.matches(raw) }) else {
                throw CommandLineError.invalidValue("--\(field.flag)", raw,
                                                    expected: "one of " + choices.map(\.commandLineName).joined(separator: ", "))
            }
            return .string(choice.value)
        }
    }

    // MARK: - Usage

    /// The `--help` text: general options, the shared target settings, then each backend's own.
    public func usage(executable: String = "Archer") -> String {
        var sections: [(title: String, rows: [(String, String)])] = []
        sections.append(("General", [
            ("-b, --backend <id>", "Debugger backend: " + descriptors.map(\.id).joined(separator: ", ")),
            (Self.logTrafficFlag, "Log the wire traffic with gdb / lldb-dap to the Wire Log tab and stdout"),
            (Self.mockFlag, "Add the mock backend (built-in kernel fixtures, no QEMU needed)"),
            ("-h, --help", "Show this help and exit"),
        ]))
        sections.append(("Target (every backend)", Self.sharedFields.map(Self.usageRow)))
        let sharedKeys = Set(Self.sharedFields.map(\.key))
        for d in descriptors {
            let rows = d.connectionFields.filter { !sharedKeys.contains($0.key) }.map(Self.usageRow)
            if !rows.isEmpty { sections.append(("\(d.displayName) (--backend \(d.id))", rows)) }
        }

        let width = min(32, sections.flatMap(\.rows).map(\.0.count).max() ?? 0)
        var lines = [
            "Usage: \(executable) [options]",
            "",
            "With --backend, connects at launch; otherwise opens the connection window with the",
            "last used settings. The options below override that backend's connection settings.",
        ]
        for section in sections {
            lines += ["", "\(section.title):"]
            for (option, help) in section.rows {
                let indented = (option.hasPrefix("--") ? "      " : "  ") + option
                let target = width + 6
                if indented.count < target {
                    lines.append(indented.padding(toLength: target, withPad: " ", startingAt: 0) + "  " + help)
                } else {
                    lines.append(indented)
                    lines.append(String(repeating: " ", count: target + 2) + help)
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    static func usageRow(_ field: ConnectionField) -> (String, String) {
        let option: String
        var help = field.label
        switch field.kind {
        case .toggle:
            option = "--[no-]\(field.flag)"
            help += " (default \(field.defaultValue.bool == true ? "on" : "off"))"
        case .number:
            option = "--\(field.flag) <n>"
            if let n = field.defaultValue.int { help += " (default \(n))" }
        case .text:
            option = "--\(field.flag) <text>"
            if let s = field.defaultValue.string, !s.isEmpty { help += " (default \(s))" }
        case .path(let spec):
            option = "--\(field.flag) <\(spec.selects == .directory ? "dir" : "path")>"
        case .choice(let choices, _):
            let names = choices.map(\.commandLineName)
            let inline = names.joined(separator: "|")
            option = "--\(field.flag) <\(inline.count <= 16 ? inline : "name")>"
            if inline.count > 16 { help += ": " + names.joined(separator: ", ") }
            if let d = field.defaultValue.string, let choice = choices.first(where: { $0.value == d }) {
                help += " (default \(choice.commandLineName))"
            }
        }
        return (option, help)
    }
}

/// A setting given on the command line.
public struct LaunchSetting: Equatable, Sendable {
    public let field: ConnectionField
    public let value: ConnectionValue

    public init(field: ConnectionField, value: ConnectionValue) {
        self.field = field
        self.value = value
    }
}

/// What the command line asked for.
public struct LaunchOptions: Equatable, Sendable {
    public var showHelp = false
    /// Log backend wire traffic (`--log-traffic`); off by default, applies to this launch only.
    public var logTraffic = false
    /// Register the mock backend (`--mock`); off by default, applies to this launch only.
    public var enableMock = false
    /// The backend to connect with at launch, if `--backend` was given.
    public var backendID: String?
    /// Settings in command-line order.
    public var settings: [LaunchSetting] = []

    public init(showHelp: Bool = false, logTraffic: Bool = false, enableMock: Bool = false,
                backendID: String? = nil, settings: [LaunchSetting] = []) {
        self.showHelp = showHelp
        self.logTraffic = logTraffic
        self.enableMock = enableMock
        self.backendID = backendID
        self.settings = settings
    }

    /// `base` with the backend and settings applied. A setting given explicitly wins over one a
    /// choice implies (`--arch x86_64` over the architecture `--fixture` picks), whatever the order.
    public func apply(to base: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = base
        if let backendID { config.selectBackend(backendID) }
        for setting in settings { config.set(setting.field, to: setting.value) }
        for setting in settings { config[setting.field.key] = setting.value }
        return config
    }
}

public enum CommandLineError: Error, Equatable, LocalizedError {
    case missingValue(String)
    case unknownOption(String)
    case unknownBackend(String, known: [String])
    case optionNotForBackend(String, backend: String, owners: [String])
    case invalidValue(String, String, expected: String)

    public var errorDescription: String? {
        switch self {
        case .missingValue(let option):
            return "\(option) needs a value."
        case .unknownOption(let option):
            return "Unknown option \(option)."
        case .unknownBackend(let name, let known):
            return "Unknown backend '\(name)'. Available: \(known.joined(separator: ", "))."
        case .optionNotForBackend(let option, let backend, let owners):
            return "\(option) is a setting of \(owners.joined(separator: ", ")), not \(backend). Pick that backend with --backend."
        case .invalidValue(let option, let value, let expected):
            return "Invalid value '\(value)' for \(option): expected \(expected)."
        }
    }
}
