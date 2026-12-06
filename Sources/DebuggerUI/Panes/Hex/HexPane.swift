import SwiftUI
import DebuggerCore

/// Hex pane chrome: header above a caller-supplied grid.
///
/// Pure view: renders a `HexPaneModel` and reports `HexPaneAction`s.
public struct HexPane<Grid: View>: View {
    public let model: HexPaneModel
    public let onAction: (HexPaneAction) -> Void
    private let grid: () -> Grid

    public init(model: HexPaneModel, onAction: @escaping (HexPaneAction) -> Void, @ViewBuilder grid: @escaping () -> Grid) {
        self.model = model
        self.onAction = onAction
        self.grid = grid
    }

    public var body: some View {
        VStack(spacing: 0) {
            HexPaneHeader(model: model, onAction: onAction)
            Divider()
            HexSearchBar(model: model, onAction: onAction)
            Divider()
            grid()
        }
    }
}

#if DEBUG
struct HexPane_Previews: PreviewProvider {
    static var previews: some View {
        HexPane(
            model: .make(baseAddress: Address(0x1000), memorySpace: .virtual,
                         capabilities: [.physicalMemoryRead, .memoryWrite], isPaused: true, inspectorLabel: ""),
            onAction: { _ in },
            grid: { Color.black }
        )
        .frame(width: 720, height: 260)
    }
}
#endif
