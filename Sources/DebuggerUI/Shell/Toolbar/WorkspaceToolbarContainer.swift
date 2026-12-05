import SwiftUI
import DebuggerCore

/// Store adapter for `WorkspaceToolbar`.
///
/// Exposed as a model property (rather than a wrapping `ToolbarContent`) so the store reads
/// happen inside `MainWindowView.body` and are observation-tracked there, as before.
extension DebugStore {
    public var toolbarModel: ToolbarModel {
        .make(
            status: status,
            sessionTitle: sessionInfo?.targetTitle,
            activity: ActivityModel(
                txActive: wireTxActive,
                rxActive: wireRxActive,
                isLoading: isLoadingContent,
                loadingLabel: activeLoadingLabel,
                showLoadedFlash: showLoadCompleteFlash
            ),
            canGoBack: navigationHistory.canGoBack,
            canGoForward: navigationHistory.canGoForward,
            architecture: architecture,
            capabilities: capabilities,
            perspectives: perspectives.choices,
            perspectiveID: workspace.perspectiveID
        )
    }

    /// Routes intents emitted by `WorkspaceToolbar`.
    public func handle(_ action: ToolbarAction) {
        switch action {
        case .connect: isConnectionSheetPresented = true
        case .back: navigateBack()
        case .forward: navigateForward()
        case .interrupt: interrupt()
        case .continue: continueExecution()
        case .stop: Task { await disconnect(killTarget: true) }
        case .stepOver(let granularity): stepOver(granularity: granularity)
        case .stepInto(let granularity): stepInto(granularity: granularity)
        case .stepOut: stepOut()
        case .setArchitecture(let arch): setArchitecture(arch)
        case .loadSymbols(let path, let offset): loadSymbols(path: path, textOffset: offset)
        case .setPerspective(let id): selectPerspective(id)
        case .toggleCommandPalette: isCommandPalettePresented.toggle()
        }
    }
}
