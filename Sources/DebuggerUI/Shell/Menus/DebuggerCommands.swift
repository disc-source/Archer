import SwiftUI

/// Store adapter for `AppMenus`: add with `.commands { DebuggerCommands(store: session) }`.
/// With no session (the connection screen is showing) the session commands are disabled.
public struct DebuggerCommands: Commands {
    let store: DebugStore?

    public init(store: DebugStore?) {
        self.store = store
    }

    public var body: some Commands {
        AppMenus(model: store?.appMenusModel ?? .noSession, onAction: { store?.handle($0) })
    }
}

extension DebugStore {
    var appMenusModel: AppMenusModel {
        .make(
            status: status,
            canGoBack: navigationHistory.canGoBack,
            canGoForward: navigationHistory.canGoForward,
            perspectives: perspectives.choices,
            perspectiveID: workspace.perspectiveID,
            visibleColumns: disassembly.visibleColumns,
            sourceTabs: source.tabs.map(\.path),
            activeSourceFile: source.activeFile,
            isSourceVisible: perspectives.visibleComponents(workspace, capabilities: capabilities).contains(.source)
        )
    }

    /// Menu items reuse the toolbar and disassembly pane handlers.
    public func handle(_ action: AppMenuAction) {
        switch action {
        case .toolbar(let toolbarAction): handle(toolbarAction)
        case .disassembly(let paneAction): handle(paneAction)
        case .sourceTab(.closeActive): source.closeActiveTab()
        case .sourceTab(.next): source.selectAdjacentTab(offset: 1)
        case .sourceTab(.previous): source.selectAdjacentTab(offset: -1)
        }
    }
}
