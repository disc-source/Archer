import SwiftUI
import DebuggerCore

/// Hex pane: header and search bar above the grid.
///
/// Pure view: renders a `HexPaneModel` and reports `HexPaneAction`s; grid intents arrive
/// wrapped in `.grid`.
public struct HexPane: View {
    public let model: HexPaneModel
    public let onAction: (HexPaneAction) -> Void

    public init(model: HexPaneModel, onAction: @escaping (HexPaneAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            HexPaneHeader(model: model, onAction: onAction)
            Divider()
            HexSearchBar(model: model, onAction: onAction)
            Divider()
            HexGridView(model: model.grid, onAction: { onAction(.grid($0)) })
        }
    }
}

#if DEBUG
struct HexPane_Previews: PreviewProvider {
    static var previews: some View {
        HexPane(
            model: .make(baseAddress: Address(0x1000), memorySpace: .virtual,
                         capabilities: [.physicalMemoryRead, .memoryWrite], isPaused: true, inspectorLabel: "",
                         chunk: MemoryChunk(address: Address(0x1000), bytes: Data((0..<64).map { UInt8($0) })),
                         architecture: .x86_64),
            onAction: { _ in }
        )
        .frame(width: 720, height: 260)
    }
}
#endif
