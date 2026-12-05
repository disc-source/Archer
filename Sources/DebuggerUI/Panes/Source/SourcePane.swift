import SwiftUI
import DebuggerCore

/// Source pane chrome: header, open-file tabs, and either the canvas or an empty state.
///
/// Pure view: renders a `SourcePaneModel`, reports `SourcePaneAction`s, and embeds the
/// canvas supplied by the caller.
public struct SourcePane<Canvas: View>: View {
    public let model: SourcePaneModel
    public let onAction: (SourcePaneAction) -> Void
    private let canvas: () -> Canvas

    public init(model: SourcePaneModel, onAction: @escaping (SourcePaneAction) -> Void, @ViewBuilder canvas: @escaping () -> Canvas) {
        self.model = model
        self.onAction = onAction
        self.canvas = canvas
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
            case .canvas:
                canvas()
            case .missing(let path):
                SourceEmptyState(missingPath: path, onAction: onAction)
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
            onAction: { _ in },
            canvas: { Color.black }
        )
        .frame(width: 640, height: 360)
    }
}
#endif
