import DebuggerCore

/// Everything the Debug and View menus display, derived from the same rules as the toolbar
/// (`ExecutionControlsModel`) and the disassembly column menu (`DisassemblyColumnMenuItem`).
public struct AppMenusModel: Hashable, Sendable {
    public let execution: ExecutionControlsModel
    public let canGoBack: Bool
    public let canGoForward: Bool
    public let perspectives: [PerspectiveChoice]
    public let perspectiveID: String
    public let columns: [DisassemblyColumnMenuItem]
    /// False while no debug session is open: the session commands are disabled.
    public let isSessionOpen: Bool

    public init(
        execution: ExecutionControlsModel,
        canGoBack: Bool,
        canGoForward: Bool,
        perspectives: [PerspectiveChoice],
        perspectiveID: String,
        columns: [DisassemblyColumnMenuItem],
        isSessionOpen: Bool = true
    ) {
        self.execution = execution
        self.canGoBack = canGoBack
        self.canGoForward = canGoForward
        self.perspectives = perspectives
        self.perspectiveID = perspectiveID
        self.columns = columns
        self.isSessionOpen = isSessionOpen
    }

    /// The menus while the connection screen shows: every session command disabled.
    public static let noSession = AppMenusModel(
        execution: ExecutionControlsModel(status: .disconnected),
        canGoBack: false,
        canGoForward: false,
        perspectives: [],
        perspectiveID: "",
        columns: [],
        isSessionOpen: false
    )

    public static func make(
        status: SessionStatus,
        canGoBack: Bool,
        canGoForward: Bool,
        perspectives: [PerspectiveChoice],
        perspectiveID: String,
        visibleColumns: Set<DisassemblyColumn>
    ) -> AppMenusModel {
        AppMenusModel(
            execution: ExecutionControlsModel(status: status),
            canGoBack: canGoBack,
            canGoForward: canGoForward,
            perspectives: perspectives,
            perspectiveID: perspectiveID,
            columns: DisassemblyColumnMenuItem.items(visibleColumns: visibleColumns)
        )
    }

    /// "Restart" once the target has exited, as on the toolbar button.
    public var continueTitle: String {
        execution.continueIsRestart ? "Restart" : "Continue"
    }
}

/// Menu intents: the toolbar's and the disassembly pane's actions, so both routes share one handler.
public enum AppMenuAction: Hashable, Sendable {
    case toolbar(ToolbarAction)
    case disassembly(DisassemblyPaneAction)
}
