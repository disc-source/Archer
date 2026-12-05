import Foundation
import DebuggerCore

/// Enablement of the run / pause / stop / step buttons.
public struct ExecutionControlsModel: Hashable, Sendable {
    /// Running targets show Pause instead of Continue.
    public let isRunning: Bool
    public let canContinue: Bool
    /// Continue becomes "Restart" once the target has exited.
    public let continueIsRestart: Bool
    public let canStop: Bool
    public let canStep: Bool

    public init(status: SessionStatus) {
        isRunning = status == .running
        canContinue = status.isConnected
        continueIsRestart = status.isExited
        canStop = status.isConnected || status == .connecting
        canStep = status.isPaused
    }
}

/// Session title + status capsule in the toolbar.
public struct SessionBadgeModel: Hashable, Sendable {
    public enum Tone: Hashable, Sendable {
        case signal, paused, running, error, idle
    }

    public let title: String
    public let detail: String
    public let tone: Tone

    public var helpText: String { "\(title) · \(detail)" }

    public init(status: SessionStatus, sessionTitle: String?) {
        title = sessionTitle ?? "No Target"

        switch status {
        case .paused(let stop): tone = stop.reason == .signalReceived ? .signal : .paused
        case .running: tone = .running
        case .error: tone = .error
        default: tone = .idle
        }

        if case .paused(let stop) = status, let sig = stop.signalName, !sig.isEmpty {
            if let meaning = stop.signalMeaning, !meaning.isEmpty {
                detail = "\(sig) (\(meaning))"
            } else {
                detail = sig
            }
        } else {
            detail = status.label
        }
    }
}

/// Wire TX/RX LEDs and the loading / loaded / idle label.
public struct ActivityModel: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case loading(String)
        case loadedFlash
        case idle
    }

    public let txActive: Bool
    public let rxActive: Bool
    public let state: State

    public init(txActive: Bool, rxActive: Bool, isLoading: Bool, loadingLabel: String?, showLoadedFlash: Bool) {
        self.txActive = txActive
        self.rxActive = rxActive
        if isLoading {
            state = .loading(loadingLabel ?? "Loading…")
        } else if showLoadedFlash {
            state = .loadedFlash
        } else {
            state = .idle
        }
    }
}

/// The "Load / Relocate Symbols" form input.
public struct SymbolLoadDraft: Hashable, Sendable {
    public var path: String
    public var offset: String

    public init(path: String = "", offset: String = "") {
        self.path = path
        self.offset = offset
    }

    public var canLoad: Bool { !path.trimmingCharacters(in: .whitespaces).isEmpty }
    /// Optional .text relocation offset; nil when blank or not valid hex.
    public var textOffset: Address? { Address(hexString: offset) }
}

/// Complete input for the window toolbar.
public struct ToolbarModel: Hashable, Sendable {
    public static let switchableArchitectures: [TargetArchitecture] = [.aarch64, .x86_64, .x86_32, .x86_16, .riscv64]

    public let execution: ExecutionControlsModel
    public let badge: SessionBadgeModel
    public let activity: ActivityModel
    public let isConnected: Bool
    public let canGoBack: Bool
    public let canGoForward: Bool
    public let architectureName: String
    /// Empty when the backend cannot switch architectures (menu hidden).
    public let archChoices: [TargetArchitecture]
    public let supportsSymbolRelocation: Bool
    public let perspectives: [PerspectiveChoice]
    public let perspectiveID: String

    public init(
        execution: ExecutionControlsModel,
        badge: SessionBadgeModel,
        activity: ActivityModel,
        isConnected: Bool,
        canGoBack: Bool,
        canGoForward: Bool,
        architectureName: String,
        archChoices: [TargetArchitecture],
        supportsSymbolRelocation: Bool,
        perspectives: [PerspectiveChoice],
        perspectiveID: String
    ) {
        self.execution = execution
        self.badge = badge
        self.activity = activity
        self.isConnected = isConnected
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.architectureName = architectureName
        self.archChoices = archChoices
        self.supportsSymbolRelocation = supportsSymbolRelocation
        self.perspectives = perspectives
        self.perspectiveID = perspectiveID
    }

    public static func make(
        status: SessionStatus,
        sessionTitle: String?,
        activity: ActivityModel,
        canGoBack: Bool,
        canGoForward: Bool,
        architecture: TargetArchitecture,
        capabilities: BackendCapabilities,
        perspectives: [PerspectiveChoice],
        perspectiveID: String
    ) -> ToolbarModel {
        ToolbarModel(
            execution: ExecutionControlsModel(status: status),
            badge: SessionBadgeModel(status: status, sessionTitle: sessionTitle),
            activity: activity,
            isConnected: status.isConnected,
            canGoBack: canGoBack,
            canGoForward: canGoForward,
            architectureName: architecture.displayName,
            archChoices: capabilities.contains(.dynamicArchSwitch) ? switchableArchitectures : [],
            supportsSymbolRelocation: capabilities.contains(.symbolRelocation),
            perspectives: perspectives,
            perspectiveID: perspectiveID
        )
    }
}

/// User intents emitted by the toolbar.
public enum ToolbarAction: Hashable, Sendable {
    case connect
    case back
    case forward
    case interrupt
    case `continue`
    case stop
    case stepOver(StepGranularity)
    case stepInto(StepGranularity)
    case stepOut
    case setArchitecture(TargetArchitecture)
    case loadSymbols(path: String, textOffset: Address?)
    case setPerspective(String)
    case toggleCommandPalette
}
