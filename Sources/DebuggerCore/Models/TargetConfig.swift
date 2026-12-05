import Foundation

/// Configuration used to initialize a session on any pluggable DebuggerBackend.
public struct TargetConnectionConfig: Codable, Sendable, Equatable {
    public enum TransportKind: String, Codable, Sendable, CaseIterable, Identifiable {
        case mockFixture = "Mock Kernel Fixture"

        public var id: String { rawValue }
    }

    public var backendID: String
    public var transport: TransportKind
    public var workingDirectory: String
    public var architecture: TargetArchitecture
    public var disassemblySyntax: DisassemblySyntax
    public var fixtureID: String

    public init(
        backendID: String = "mock",
        transport: TransportKind = .mockFixture,
        workingDirectory: String = "",
        architecture: TargetArchitecture = .aarch64,
        disassemblySyntax: DisassemblySyntax = .intel,
        fixtureID: String = "aarch64-kernel-boot"
    ) {
        self.backendID = backendID
        self.transport = transport
        self.workingDirectory = workingDirectory
        self.architecture = architecture
        self.disassemblySyntax = disassemblySyntax
        self.fixtureID = fixtureID
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.backendID = try c.decodeIfPresent(String.self, forKey: .backendID) ?? "mock"
        self.transport = try c.decodeIfPresent(TransportKind.self, forKey: .transport) ?? .mockFixture
        self.workingDirectory = try c.decodeIfPresent(String.self, forKey: .workingDirectory) ?? ""
        self.architecture = try c.decodeIfPresent(TargetArchitecture.self, forKey: .architecture) ?? .aarch64
        self.disassemblySyntax = try c.decodeIfPresent(DisassemblySyntax.self, forKey: .disassemblySyntax) ?? .intel
        self.fixtureID = try c.decodeIfPresent(String.self, forKey: .fixtureID) ?? "aarch64-kernel-boot"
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
    case debugger
    case target
    case monitor
    case log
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
