import SwiftUI
import DebuggerCore

/// Disassembly pane chrome: header above a caller-supplied canvas.
///
/// Pure view: renders a `DisassemblyPaneModel` and reports `DisassemblyPaneAction`s.
public struct DisassemblyPane<Canvas: View>: View {
    public let model: DisassemblyPaneModel
    public let onAction: (DisassemblyPaneAction) -> Void
    private let canvas: () -> Canvas

    public init(model: DisassemblyPaneModel, onAction: @escaping (DisassemblyPaneAction) -> Void, @ViewBuilder canvas: @escaping () -> Canvas) {
        self.model = model
        self.onAction = onAction
        self.canvas = canvas
    }

    public var body: some View {
        VStack(spacing: 0) {
            DisassemblyPaneHeader(model: model, onAction: onAction)
            Divider()
            canvas()
        }
    }
}

#if DEBUG
struct DisassemblyPane_Previews: PreviewProvider {
    static var previews: some View {
        DisassemblyPane(
            model: .make(
                pc: Address(0x1000), items: [], frames: [StackFrame(level: 0, address: Address(0x1000), functionName: "kmain")],
                includeRelated: true, architecture: .x86_64, syntax: .intel, mode: .assemblyOnly,
                visibleColumns: DisassemblyColumn.defaultVisible
            ),
            onAction: { _ in },
            canvas: { Color.black }
        )
        .frame(width: 900, height: 300)
    }
}
#endif
