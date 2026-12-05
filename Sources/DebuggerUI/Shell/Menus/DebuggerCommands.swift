import SwiftUI

/// Store adapter for `AppMenus`: add with `.commands { DebuggerCommands(store: store) }`.
public struct DebuggerCommands: Commands {
    let store: DebugStore

    public init(store: DebugStore) {
        self.store = store
    }

    public var body: some Commands {
        AppMenus(model: store.appMenusModel, onAction: store.handle)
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
            visibleColumns: disassembly.visibleColumns
        )
    }

    /// Menu items reuse the toolbar and disassembly pane handlers.
    public func handle(_ action: AppMenuAction) {
        switch action {
        case .toolbar(let toolbarAction): handle(toolbarAction)
        case .disassembly(let paneAction): handle(paneAction)
        }
    }
}
