import DebuggerCore

/// Everything the Debug and View menus display, derived from the same rules as the toolbar
/// (`ExecutionControlsModel`) and the disassembly column menu (`DisassemblyColumnMenuItem`).
public struct AppMenusModel: Hashable, Sendable {
    public let execution: ExecutionControlsModel
    public let canGoBack: Bool
    public let canGoForward: Bool
    public let perspective: WorkspacePerspective
    public let columns: [DisassemblyColumnMenuItem]

    public init(
        execution: ExecutionControlsModel,
        canGoBack: Bool,
        canGoForward: Bool,
        perspective: WorkspacePerspective,
        columns: [DisassemblyColumnMenuItem]
    ) {
        self.execution = execution
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.perspective = perspective
        self.columns = columns
    }

    public static func make(
        status: SessionStatus,
        canGoBack: Bool,
        canGoForward: Bool,
        perspective: WorkspacePerspective,
        visibleColumns: Set<DisassemblyColumn>
    ) -> AppMenusModel {
        AppMenusModel(
            execution: ExecutionControlsModel(status: status),
            canGoBack: canGoBack,
            canGoForward: canGoForward,
            perspective: perspective,
            columns: DisassemblyColumnMenuItem.items(visibleColumns: visibleColumns)
        )
    }

    /// "Restart" once the target has exited, as on the toolbar button.
    public var continueTitle: String {
        execution.continueIsRestart ? "Restart" : "Continue"
    }

    /// Menu titles for the perspective switch (⌘1–3).
    public static func perspectiveTitle(_ perspective: WorkspacePerspective) -> String {
        switch perspective {
        case .sourceFirst: return "Source-First Perspective"
        case .hybrid: return "Hybrid Source + Disassembly"
        case .reversing: return "Low-Level 4-Pane Perspective"
        }
    }
}

/// Menu intents: the toolbar's and the disassembly pane's actions, so both routes share one handler.
public enum AppMenuAction: Hashable, Sendable {
    case toolbar(ToolbarAction)
    case disassembly(DisassemblyPaneAction)
}
