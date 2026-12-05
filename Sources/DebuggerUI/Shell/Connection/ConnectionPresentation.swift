import DebuggerCore

/// One selectable backend card in the connection form.
public struct BackendCardModel: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let subtitle: String
    public let iconName: String
    public let isSelected: Bool

    public init(id: String, displayName: String, subtitle: String, iconName: String, isSelected: Bool) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.iconName = iconName
        self.isSelected = isSelected
    }

    public static func make(descriptors: [BackendDescriptor], selectedID: String) -> [BackendCardModel] {
        descriptors.map { desc in
            BackendCardModel(
                id: desc.id,
                displayName: desc.displayName,
                subtitle: desc.subtitle,
                iconName: iconName(forBackend: desc.id),
                isSelected: desc.id == selectedID
            )
        }
    }

    static func iconName(forBackend id: String) -> String {
        switch id {
        case ConnectionConfigEditor.mockBackendID: return "testtube.2"
        case ConnectionConfigEditor.lldbBackendID: return "apple.terminal"
        default: return "network"
        }
    }
}

/// A canned kernel scenario offered by the mock backend.
public struct MockFixtureOption: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let architecture: TargetArchitecture

    public static let all: [MockFixtureOption] = [
        MockFixtureOption(id: "aarch64-kernel-boot", title: "QEMU AArch64 Kernel (MMU Page Table Setup)", architecture: .aarch64),
        MockFixtureOption(id: "x86_64-kernel-paging", title: "QEMU x86-64 Kernel (Page Fault Handler)", architecture: .x86_64),
    ]
}

/// Pure edits applied to the draft connection config by the form.
public enum ConnectionConfigEditor {
    public static let mockBackendID = "mock"
    public static let gdbBackendID = "gdb-mi3"
    public static let lldbBackendID = "lldb-dap"

    /// Selects a backend and a transport it supports: the mock uses its fixtures, LLDB launches a
    /// local process, and GDB keeps its remote transport (TCP unless SSH was already chosen).
    public static func selectingBackend(_ id: String, in config: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = config
        config.backendID = id
        switch id {
        case mockBackendID:
            config.transport = .mockFixture
        case lldbBackendID:
            config.transport = .localProcess
        default:
            if config.transport == .mockFixture || config.transport == .localProcess {
                config.transport = .remoteTCP
            }
        }
        return config
    }

    /// Selects a mock fixture and the architecture it runs on (AArch64 for unknown ids).
    public static func selectingFixture(_ id: String, in config: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = config
        config.fixtureID = id
        config.architecture = MockFixtureOption.all.first { $0.id == id }?.architecture ?? .aarch64
        return config
    }
}

/// Which backend-specific settings the form shows.
public enum ConnectionSettingsSection: Equatable, Sendable {
    case mockFixture
    /// GDB/MI3: transport, gdb binary, SSH target, host:port, ELF symbols, architecture, extended-remote.
    case gdb
    /// LLDB (lldb-dap): executable, arguments, working directory, lldb-dap binary, stop on entry.
    case lldb
    /// A backend the form has no settings for.
    case none
}

/// GDB-specific choices derived from the draft config.
public struct GDBSettingsModel: Equatable, Sendable {
    public let transports: [TargetConnectionConfig.TransportKind]
    public let showsSSHTarget: Bool
    public let architectures: [TargetArchitecture]
    /// The Intel / AT&T picker only applies to x86 targets.
    public let showsSyntaxPicker: Bool

    public init(config: TargetConnectionConfig) {
        transports = [.remoteTCP, .sshRemote]
        showsSSHTarget = config.transport == .sshRemote
        architectures = [.aarch64, .x86_64, .x86_32, .x86_16, .riscv64, .arm32, .unknown]
        showsSyntaxPicker = [.x86_64, .x86_32, .x86_16].contains(config.architecture)
    }
}

/// Everything the backend / configuration / diagnostics form shows, apart from the draft config.
public struct ConnectionFormModel: Equatable, Sendable {
    public let backends: [BackendCardModel]
    public let backendID: String
    public let section: ConnectionSettingsSection
    public let showsFixturePicker: Bool
    public let fixtureOptions: [MockFixtureOption]
    /// Set only when `section == .gdb`.
    public let gdb: GDBSettingsModel?
    public let testResult: ConnectionTestResult?

    public init(backends: [BackendCardModel], backendID: String, section: ConnectionSettingsSection,
                fixtureOptions: [MockFixtureOption], gdb: GDBSettingsModel?, testResult: ConnectionTestResult?) {
        self.backends = backends
        self.backendID = backendID
        self.section = section
        self.showsFixturePicker = section == .mockFixture
        self.fixtureOptions = fixtureOptions
        self.gdb = gdb
        self.testResult = testResult
    }

    public static func make(descriptors: [BackendDescriptor], config: TargetConnectionConfig, testResult: ConnectionTestResult?) -> ConnectionFormModel {
        let section = settingsSection(forBackend: config.backendID)
        return ConnectionFormModel(
            backends: BackendCardModel.make(descriptors: descriptors, selectedID: config.backendID),
            backendID: config.backendID,
            section: section,
            fixtureOptions: section == .mockFixture ? MockFixtureOption.all : [],
            gdb: section == .gdb ? GDBSettingsModel(config: config) : nil,
            testResult: testResult
        )
    }

    static func settingsSection(forBackend id: String) -> ConnectionSettingsSection {
        switch id {
        case ConnectionConfigEditor.mockBackendID: return .mockFixture
        case ConnectionConfigEditor.gdbBackendID: return .gdb
        case ConnectionConfigEditor.lldbBackendID: return .lldb
        default: return .none
        }
    }
}

/// State of the Test / Connect / Disconnect buttons and the error banner.
public struct ConnectionControlsModel: Hashable, Sendable {
    public let isTesting: Bool
    public let isConnecting: Bool
    /// Test and Connect are disabled while either operation is in flight.
    public let isBusy: Bool
    /// Disconnect is only offered while a session is live.
    public let canDisconnect: Bool
    /// Message from the last failed connect attempt.
    public let errorMessage: String?

    public init(status: SessionStatus, isTesting: Bool) {
        self.isTesting = isTesting
        isConnecting = status == .connecting
        isBusy = isTesting || status == .connecting
        canDisconnect = status.isConnected
        if case .error(let message) = status {
            errorMessage = message
        } else {
            errorMessage = nil
        }
    }
}

/// User intents emitted by the startup page, the connection sheet, and the form.
public enum ConnectionAction: Equatable, Sendable {
    case test(TargetConnectionConfig)
    case connect(TargetConnectionConfig)
    case disconnect
    case dismiss
    /// The draft changed, so the previous diagnostic no longer applies.
    case clearTestResult
}
