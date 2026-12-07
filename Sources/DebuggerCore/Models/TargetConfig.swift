import Foundation

/// Configuration used to initialize a session on any pluggable DebuggerBackend.
///
/// The shared properties are read across the app; everything backend-specific lives in
/// `settings`, described by the backend's `ConnectionField`s. Encoded flat (shared and
/// backend keys side by side), so configs saved before the split still decode.
public struct TargetConnectionConfig: Codable, Sendable, Equatable {
    /// Setting keys that map to the shared properties rather than `settings`.
    public enum CommonKey {
        public static let backendID = "backendID"
        public static let workingDirectory = "workingDirectory"
        public static let architecture = "architecture"
        public static let disassemblySyntax = "disassemblySyntax"
        static let all: Set<String> = [backendID, workingDirectory, architecture, disassemblySyntax]
    }

    /// The setting naming the perspective a session opens in (a perspective id); empty or
    /// missing means automatic: Low-Level when the target has no source-level debug info.
    public static let startPerspectiveKey = "startPerspective"

    public var backendID: String
    public var workingDirectory: String
    public var architecture: TargetArchitecture
    public var disassemblySyntax: DisassemblySyntax
    /// Backend-specific values by `ConnectionField.key`; missing keys take the field default.
    public var settings: [String: ConnectionValue]

    public init(
        backendID: String = "mock",
        workingDirectory: String = "",
        architecture: TargetArchitecture = .aarch64,
        disassemblySyntax: DisassemblySyntax = .intel,
        settings: [String: ConnectionValue] = [:]
    ) {
        self.backendID = backendID
        self.workingDirectory = workingDirectory
        self.architecture = architecture
        self.disassemblySyntax = disassemblySyntax
        self.settings = settings.filter { !CommonKey.all.contains($0.key) }
    }

    /// The stored value for `key`, shared properties included; `nil` if never set.
    public subscript(key: String) -> ConnectionValue? {
        get {
            switch key {
            case CommonKey.backendID: return .string(backendID)
            case CommonKey.workingDirectory: return .string(workingDirectory)
            case CommonKey.architecture: return .string(architecture.rawValue)
            case CommonKey.disassemblySyntax: return .string(disassemblySyntax.rawValue)
            default: return settings[key]
            }
        }
        set {
            switch key {
            case CommonKey.backendID:
                if let v = newValue?.string { backendID = v }
            case CommonKey.workingDirectory:
                workingDirectory = newValue?.string ?? ""
            case CommonKey.architecture:
                if let v = newValue?.string.flatMap(TargetArchitecture.init(rawValue:)) { architecture = v }
            case CommonKey.disassemblySyntax:
                if let v = newValue?.string.flatMap(DisassemblySyntax.init(rawValue:)) { disassemblySyntax = v }
            default:
                settings[key] = newValue
            }
        }
    }

    /// The value of `field`, or its default when unset or of another type.
    public func value(_ field: ConnectionField) -> ConnectionValue {
        guard let stored = self[field.key] else { return field.defaultValue }
        switch (stored, field.defaultValue) {
        case (.string, .string), (.int, .int), (.bool, .bool): return stored
        default: return field.defaultValue
        }
    }

    /// Sets `field`, plus whatever the chosen option of a choice field implies.
    public mutating func set(_ field: ConnectionField, to value: ConnectionValue) {
        self[field.key] = value
        if case .choice(let choices, _) = field.kind,
           let choice = choices.first(where: { .string($0.value) == value }) {
            for (key, implied) in choice.implies {
                self[key] = implied
            }
        }
    }

    /// A copy with `field` set (see `set(_:to:)`).
    public func setting(_ field: ConnectionField, to value: ConnectionValue) -> TargetConnectionConfig {
        var copy = self
        copy.set(field, to: value)
        return copy
    }

    /// Where a backend's working directory is kept while another backend is selected.
    static func stashedWorkingDirectoryKey(_ backendID: String) -> String {
        "\(CommonKey.workingDirectory).\(backendID)"
    }

    /// Switches to backend `id`. Each backend keeps its own working directory: the current one
    /// is set aside for the backend being left, and `id`'s own is restored (empty if it has none).
    /// Every other setting carries over.
    public mutating func selectBackend(_ id: String) {
        guard id != backendID else { return }
        let leaving = Self.stashedWorkingDirectoryKey(backendID)
        settings[leaving] = workingDirectory.isEmpty ? nil : .string(workingDirectory)
        let entering = Self.stashedWorkingDirectoryKey(id)
        workingDirectory = settings[entering]?.string ?? ""
        settings[entering] = nil
        backendID = id
    }

    /// The working directory without surrounding whitespace; nil when none is set.
    public var effectiveWorkingDirectory: String? {
        let trimmed = workingDirectory.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// A Test Connection check for the working directory; nil when none is set.
    public func workingDirectoryCheck(fileManager fm: FileManager = .default) -> ConnectionTestCheck? {
        guard let dir = effectiveWorkingDirectory else { return nil }
        if let issue = PathValidator.directoryIssue(workingDirectory, fileManager: fm), issue.severity == .error {
            return ConnectionTestCheck(label: "Working Directory", passed: false, detail: "\(issue.message) \(dir)")
        }
        return ConnectionTestCheck(label: "Working Directory", passed: true, detail: dir)
    }

    /// Throws `launchFailed` when the working directory is set but unusable.
    public func requireUsableWorkingDirectory(fileManager fm: FileManager = .default) throws {
        if let check = workingDirectoryCheck(fileManager: fm), !check.passed {
            throw BackendError.launchFailed("Working directory: \(check.detail)")
        }
    }

    public func string(_ field: ConnectionField) -> String { value(field).string ?? "" }
    public func int(_ field: ConnectionField) -> Int { value(field).int ?? 0 }
    public func bool(_ field: ConnectionField) -> Bool { value(field).bool ?? false }

    private struct AnyKey: CodingKey {
        let stringValue: String
        init(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        func common<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
            try? c.decodeIfPresent(type, forKey: AnyKey(stringValue: key))
        }
        backendID = common(String.self, CommonKey.backendID) ?? "mock"
        workingDirectory = common(String.self, CommonKey.workingDirectory) ?? ""
        architecture = common(TargetArchitecture.self, CommonKey.architecture) ?? .aarch64
        disassemblySyntax = common(DisassemblySyntax.self, CommonKey.disassemblySyntax) ?? .intel
        var settings: [String: ConnectionValue] = [:]
        for key in c.allKeys where !CommonKey.all.contains(key.stringValue) {
            // Values that are not a string, number or bool (from older formats) are dropped.
            if let value = try? c.decode(ConnectionValue.self, forKey: key) {
                settings[key.stringValue] = value
            }
        }
        self.settings = settings
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: AnyKey.self)
        for (key, value) in settings {
            try c.encode(value, forKey: AnyKey(stringValue: key))
        }
        try c.encode(backendID, forKey: AnyKey(stringValue: CommonKey.backendID))
        try c.encode(workingDirectory, forKey: AnyKey(stringValue: CommonKey.workingDirectory))
        try c.encode(architecture, forKey: AnyKey(stringValue: CommonKey.architecture))
        try c.encode(disassemblySyntax, forKey: AnyKey(stringValue: CommonKey.disassemblySyntax))
    }
}

public struct ConnectionTestCheck: Identifiable, Sendable, Equatable {
    public let id = UUID()
    public let label: String
    public let passed: Bool
    public let detail: String

    public init(label: String, passed: Bool, detail: String) {
        self.label = label
        self.passed = passed
        self.detail = detail
    }
}

public struct ConnectionTestResult: Sendable, Equatable {
    public let success: Bool
    public let summary: String
    public let checks: [ConnectionTestCheck]

    public init(success: Bool, summary: String, checks: [ConnectionTestCheck]) {
        self.success = success
        self.summary = summary
        self.checks = checks
    }
}

/// Settings read from a live target for the connection form, and a report of what was found.
public struct ConnectionDetailsResult: Sendable, Equatable {
    /// Values to write into the draft config, by field key.
    public let updates: [String: ConnectionValue]
    public let report: ConnectionTestResult

    public init(updates: [String: ConnectionValue], report: ConnectionTestResult) {
        self.updates = updates
        self.report = report
    }

    public static func unsupported(_ backendName: String) -> ConnectionDetailsResult {
        ConnectionDetailsResult(
            updates: [:],
            report: ConnectionTestResult(success: false, summary: "\(backendName) cannot fetch target details", checks: [])
        )
    }
}

public struct SessionInfo: Sendable, Equatable {
    public let backendID: String
    public let targetTitle: String
    public let architecture: TargetArchitecture
    public let initialPC: Address?
    public let isRemote: Bool

    public init(
        backendID: String,
        targetTitle: String,
        architecture: TargetArchitecture,
        initialPC: Address?,
        isRemote: Bool
    ) {
        self.backendID = backendID
        self.targetTitle = targetTitle
        self.architecture = architecture
        self.initialPC = initialPC
        self.isRemote = isRemote
    }
}

public struct SymbolModule: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let path: String
    public let baseAddress: Address?
    public let hasDebugSymbols: Bool

    public init(id: String = UUID().uuidString, name: String, path: String, baseAddress: Address?, hasDebugSymbols: Bool) {
        self.id = id
        self.name = name
        self.path = path
        self.baseAddress = baseAddress
        self.hasDebugSymbols = hasDebugSymbols
    }
}

public enum ConsoleStream: String, Sendable {
    /// The debugger's replies to console commands.
    case debugger
    /// The debugged program's output.
    case target
    /// QEMU monitor commands and their output.
    case monitor
    /// The debugger's own log messages and stderr (gdb's `&` stream, lldb-dap's stderr).
    /// Archer's own messages go to `ArcherLog.session`, not here.
    case log
    /// Protocol traffic with gdb / lldb-dap, sent only with `--log-traffic` (`.wireTrafficLog`).
    case wire
}

public enum BackendError: Error, LocalizedError, Sendable {
    case notConnected
    case alreadyConnected
    case launchFailed(String)
    case protocolError(String)
    case commandFailed(command: String, message: String)
    case unsupportedCapability(String)
    case cancelled
    case invalidAddress(String)

    public var errorDescription: String? {
        switch self {
        case .notConnected:
            return "Debugger backend is not connected."
        case .alreadyConnected:
            return "Debugger backend is already connected."
        case .launchFailed(let detail):
            return "Failed to launch backend: \(detail)"
        case .protocolError(let detail):
            return "Backend protocol error: \(detail)"
        case .commandFailed(let cmd, let msg):
            return "Command '\(cmd)' failed: \(msg)"
        case .unsupportedCapability(let name):
            return "Active backend does not support \(name)."
        case .cancelled:
            return "Debugger operation was cancelled."
        case .invalidAddress(let raw):
            return "Invalid address: \(raw)"
        }
    }
}
