import Foundation
import DebuggerCore

/// How the GDB/MI3 backend reaches gdb. Raw values match configs saved before settings moved
/// into the backend.
public enum GDBTransport: String, CaseIterable, Sendable {
    case remoteTCP = "Remote TCP (QEMU / gdbserver)"
    case sshRemote = "SSH Remote GDB"

    /// The name accepted on the command line.
    public var commandLineName: String {
        switch self {
        case .remoteTCP: return "tcp"
        case .sshRemote: return "ssh"
        }
    }
}

/// Discovers installed cross-GDB and GNU GDB binaries on macOS (Homebrew / PATH).
public enum GDBPathDetector {
    public static let candidateNames = [
        "aarch64-elf-gdb",
        "x86_64-elf-gdb",
        "arm-none-eabi-gdb",
        "riscv64-elf-gdb",
        "gdb-multiarch",
        "gdb"
    ]
    public static let searchDirectories = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin"]

    public static func discoverInstalledBinaries() -> [String] {
        ExecutableLocator.existing(names: candidateNames, in: searchDirectories)
    }

    public static func defaultPath() -> String {
        discoverInstalledBinaries().first ?? "/opt/homebrew/bin/aarch64-elf-gdb"
    }
}

/// The GDB/MI3 backend's connection settings: the form fields and their typed values.
public struct GDBConnectionSettings: Equatable, Sendable {
    public enum Field {
        public static let transport = ConnectionField(
            key: "transport", label: "Transport",
            kind: .choice(GDBTransport.allCases.map { ConnectionChoice($0.rawValue, title: $0.rawValue, aliases: [$0.commandLineName]) }),
            defaultValue: .string(GDBTransport.remoteTCP.rawValue)
        )
        public static let gdbBinaryPath = ConnectionField(
            key: "gdbBinaryPath", label: "GDB Binary Path",
            kind: .path(ConnectionPathSpec(browseTitle: "Select GDB Executable", detect: { GDBPathDetector.discoverInstalledBinaries() })),
            defaultValue: .string(GDBPathDetector.defaultPath())
        )
        public static let sshTarget = ConnectionField(
            key: "sshTarget", label: "SSH Target (e.g. user@linux-vm)", kind: .text, defaultValue: .string(""),
            visibleWhen: ConnectionCondition("transport", isOneOf: [.string(GDBTransport.sshRemote.rawValue)])
        )
        public static let host = ConnectionField(
            key: "host", label: "Remote Host", kind: .text, defaultValue: .string("127.0.0.1")
        )
        public static let port = ConnectionField(
            key: "port", label: "Port", kind: .number, defaultValue: .int(1234), sharesRow: true,
            refresh: .remoteDetails
        )
        public static let symbolFilePath = ConnectionField(
            key: "symbolFilePath", label: "ELF Symbol File (optional)",
            kind: .path(ConnectionPathSpec(browseTitle: "Select ELF Symbol File")),
            defaultValue: .string(""),
            derives: [
                .parentDirectory(into: TargetConnectionConfig.CommonKey.workingDirectory),
                .architecture(into: TargetConnectionConfig.CommonKey.architecture),
            ]
        )
        /// Hex load offset for the symbol file's .text; not shown in the form.
        public static let symbolTextOffset = ConnectionField(
            key: "symbolTextOffset", label: "Symbol .text Offset", kind: .text, defaultValue: .string("")
        )
        public static let useExtendedRemote = ConnectionField(
            key: "useExtendedRemote", label: "Use extended-remote protocol", kind: .toggle, defaultValue: .bool(false)
        )
        public static let architecture = ConnectionField.architecture([.aarch64, .x86_64, .x86_32, .x86_16, .riscv64, .arm32, .unknown])
    }

    /// The form, in display order.
    public static let fields: [ConnectionField] = [
        Field.transport, Field.gdbBinaryPath, Field.sshTarget, Field.host, Field.port,
        Field.symbolFilePath, .workingDirectory(), Field.architecture, .x86DisassemblySyntax, Field.useExtendedRemote,
    ]

    /// What the connection form inspects: the ELF symbol file.
    public static let targetFiles = TargetFileSupport(
        formats: [.elf],
        programFieldKey: Field.symbolFilePath.key,
        emptyProgramNote: TargetNote(
            .info, "No symbol file: code shows as bare addresses, with no function names or source.",
            fix: "Pick the ELF the target runs, or ask the stub for it with ↻ beside the port."
        )
    )

    public var transport: GDBTransport
    public var gdbBinaryPath: String
    public var sshTarget: String
    public var host: String
    public var port: Int
    public var symbolFilePath: String
    public var symbolTextOffset: Address?
    public var useExtendedRemote: Bool

    public init(_ config: TargetConnectionConfig) {
        transport = GDBTransport(rawValue: config.string(Field.transport)) ?? .remoteTCP
        gdbBinaryPath = config.string(Field.gdbBinaryPath)
        sshTarget = config.string(Field.sshTarget)
        host = config.string(Field.host)
        port = config.int(Field.port)
        symbolFilePath = config.string(Field.symbolFilePath)
        symbolTextOffset = Address(hexString: config.string(Field.symbolTextOffset))
        useExtendedRemote = config.bool(Field.useExtendedRemote)
    }

}
