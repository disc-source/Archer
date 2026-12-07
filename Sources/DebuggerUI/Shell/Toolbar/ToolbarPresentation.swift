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
        canStop = (status.isConnected && !status.isExited) || status == .connecting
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

/// Which symbol-loading form the toolbar offers, from the backend's capabilities.
public enum SymbolLoadKind: Hashable, Sendable {
    /// An ELF / symbol file with an optional .text load offset (GDB `add-symbol-file`).
    case relocatable
    /// A debug-symbol file for an image already loaded, such as a dSYM (LLDB `target symbols add`).
    case debugSymbols

    public static func make(capabilities: BackendCapabilities) -> SymbolLoadKind? {
        if capabilities.contains(.symbolRelocation) { return .relocatable }
        if capabilities.contains(.debugSymbolLoading) { return .debugSymbols }
        return nil
    }

    public var title: String {
        switch self {
        case .relocatable: "Load / Relocate Symbols"
        case .debugSymbols: "Load Debug Symbols (dSYM)"
        }
    }

    public var help: String {
        switch self {
        case .relocatable: "Load or Relocate Symbol File (add-symbol-file)"
        case .debugSymbols: "Load a dSYM or Other Debug Symbol File (target symbols add)"
        }
    }

    public var pathPlaceholder: String {
        switch self {
        case .relocatable: "ELF / Symbol file path…"
        case .debugSymbols: "dSYM bundle path…"
        }
    }

    public var browseTitle: String {
        switch self {
        case .relocatable: "Select Symbol File"
        case .debugSymbols: "Select dSYM Bundle"
        }
    }

    /// Whether the form asks for a .text load offset.
    public var showsOffset: Bool { self == .relocatable }

    /// Whether the picker accepts bundle directories (a `.dSYM` is one).
    public var allowsBundles: Bool { self == .debugSymbols }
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
    /// nil when the backend cannot load symbol files (button hidden).
    public let symbolLoad: SymbolLoadKind?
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
        symbolLoad: SymbolLoadKind?,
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
        self.symbolLoad = symbolLoad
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
            symbolLoad: SymbolLoadKind.make(capabilities: capabilities),
            perspectives: perspectives,
            perspectiveID: perspectiveID
        )
    }
}

/// User intents emitted by the toolbar.
public enum ToolbarAction: Hashable, Sendable {
    /// End the session; the host then shows the connection screen.
    case switchBackend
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
}
