import Foundation

/// Configuration used to initialize a session on any pluggable DebuggerBackend.
public struct TargetConnectionConfig: Codable, Sendable, Equatable {
    public enum TransportKind: String, Codable, Sendable, CaseIterable, Identifiable {
        case remoteTCP = "Remote TCP (QEMU / gdbserver)"
        case sshRemote = "SSH Remote GDB"
        case localProcess = "Local Executable"
        case mockFixture = "Mock Kernel Fixture"

        public var id: String { rawValue }
    }

    public var backendID: String
    public var transport: TransportKind
    public var gdbBinaryPath: String
    public var host: String
    public var port: Int
    public var sshTarget: String
    public var symbolFilePath: String
    public var symbolTextOffset: Address?
    public var workingDirectory: String
    public var architecture: TargetArchitecture
    public var disassemblySyntax: DisassemblySyntax
    public var fixtureID: String
    public var useExtendedRemote: Bool

    public init(
        backendID: String = "mock",
        transport: TransportKind = .mockFixture,
        gdbBinaryPath: String = "/opt/homebrew/bin/aarch64-elf-gdb",
        host: String = "127.0.0.1",
        port: Int = 1234,
        sshTarget: String = "",
        symbolFilePath: String = "",
        symbolTextOffset: Address? = nil,
        workingDirectory: String = "",
        architecture: TargetArchitecture = .aarch64,
        disassemblySyntax: DisassemblySyntax = .intel,
        fixtureID: String = "aarch64-kernel-boot",
        useExtendedRemote: Bool = false
    ) {
        self.backendID = backendID
        self.transport = transport
        self.gdbBinaryPath = gdbBinaryPath
        self.host = host
        self.port = port
        self.sshTarget = sshTarget
        self.symbolFilePath = symbolFilePath
        self.symbolTextOffset = symbolTextOffset
        self.workingDirectory = workingDirectory
        self.architecture = architecture
        self.disassemblySyntax = disassemblySyntax
        self.fixtureID = fixtureID
        self.useExtendedRemote = useExtendedRemote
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
