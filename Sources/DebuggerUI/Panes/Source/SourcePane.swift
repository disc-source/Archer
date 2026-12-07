import SwiftUI

/// Source pane: header, open-file tabs, and either the canvas or an empty state.
///
/// Pure view: renders a `SourcePaneModel` and reports `SourcePaneAction`s; canvas intents arrive
/// wrapped in `.canvas`. Hover cards are fetched through `evaluateHover`.
public struct SourcePane: View {
    public let model: SourcePaneModel
    public let onAction: (SourcePaneAction) -> Void
    public let evaluateHover: ((String) async -> SourceHoverCardViewModel?)?

    public init(
        model: SourcePaneModel,
        onAction: @escaping (SourcePaneAction) -> Void,
        evaluateHover: ((String) async -> SourceHoverCardViewModel?)? = nil
    ) {
        self.model = model
        self.onAction = onAction
        self.evaluateHover = evaluateHover
    }

    public var body: some View {
        VStack(spacing: 0) {
            SourcePaneHeader(
                model: model.header,
                availableFiles: model.availableFiles,
                openPaths: model.openPaths,
                onAction: onAction
            )

            if !model.tabs.isEmpty {
                Divider()
                SourceTabBar(tabs: model.tabs, onAction: onAction)
            }

            Divider()

            switch model.content {
            case .canvas(let canvas):
                SourceCanvasView(model: canvas, onAction: { onAction(.canvas($0)) }, evaluateHover: evaluateHover)
            case .missing(let path):
                SourceEmptyState(missingPath: path, onAction: onAction)
            case .noDebugInfo(let canLoadSymbols):
                SourceNoDebugInfoState(canLoadSymbols: canLoadSymbols, onAction: onAction)
            case .noFile:
                SourceEmptyState(missingPath: nil, onAction: onAction)
            }
        }
    }
}

#if DEBUG
struct SourcePane_Previews: PreviewProvider {
    static var previews: some View {
        SourcePane(
            model: .make(
                activeFile: "/src/kernel/main.c", activeLine: 42, pcFile: "/src/kernel/main.c",
                activeLines: [], missingPath: "/build/kernel/mmu.c",
                openTabs: [OpenSourceTab(path: "/src/kernel/main.c", lines: []), OpenSourceTab(path: "/src/kernel/mmu.c", lines: [])],
                breakpoints: [], availableFiles: ["/src/kernel/main.c", "/src/kernel/mmu.c"]
            ),
            onAction: { _ in }
        )
        .frame(width: 640, height: 360)
    }
}
#endif
