import Foundation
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
                iconName: desc.id == ConnectionConfigEditor.mockBackendID ? "testtube.2" : "network",
                isSelected: desc.id == selectedID
            )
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

    /// Selects a backend; the mock backend always uses the fixture transport.
    public static func selectingBackend(_ id: String, in config: TargetConnectionConfig) -> TargetConnectionConfig {
        var config = config
        config.backendID = id
        if id == mockBackendID {
            config.transport = .mockFixture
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

/// Everything the backend / configuration / diagnostics form shows, apart from the draft config.
public struct ConnectionFormModel: Equatable, Sendable {
    public let backends: [BackendCardModel]
    public let backendID: String
    public let showsFixturePicker: Bool
    public let fixtureOptions: [MockFixtureOption]
    public let testResult: ConnectionTestResult?

    public init(backends: [BackendCardModel], backendID: String, showsFixturePicker: Bool,
                fixtureOptions: [MockFixtureOption], testResult: ConnectionTestResult?) {
        self.backends = backends
        self.backendID = backendID
        self.showsFixturePicker = showsFixturePicker
        self.fixtureOptions = fixtureOptions
        self.testResult = testResult
    }

    public static func make(descriptors: [BackendDescriptor], config: TargetConnectionConfig, testResult: ConnectionTestResult?) -> ConnectionFormModel {
        let isMock = config.backendID == ConnectionConfigEditor.mockBackendID
        return ConnectionFormModel(
            backends: BackendCardModel.make(descriptors: descriptors, selectedID: config.backendID),
            backendID: config.backendID,
            showsFixturePicker: isMock,
            fixtureOptions: isMock ? MockFixtureOption.all : [],
            testResult: testResult
        )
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
