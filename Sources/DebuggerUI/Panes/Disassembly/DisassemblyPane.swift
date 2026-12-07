import SwiftUI
import DebuggerCore

/// Disassembly pane: header above the canvas.
///
/// Pure view: renders a `DisassemblyPaneViewModel` and reports `DisassemblyPaneAction`s;
/// canvas intents arrive wrapped in `.canvas`.
public struct DisassemblyPane: View {
    public let model: DisassemblyPaneViewModel
    public let onAction: (DisassemblyPaneAction) -> Void

    public init(model: DisassemblyPaneViewModel, onAction: @escaping (DisassemblyPaneAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            DisassemblyPaneHeader(model: model.header, onAction: onAction)
            Divider()
            DisassemblyCanvasView(model: model.canvas, onAction: { onAction(.canvas($0)) })
        }
    }
}

#if DEBUG
struct DisassemblyPane_Previews: PreviewProvider {
    static var previews: some View {
        DisassemblyPane(
            model: .make(
                items: [DisassemblyItem(instruction: DisassemblyInstruction(
                    address: Address(0x1000), opcodes: "55", fullText: "push rbp", functionName: "kmain", functionOffset: 0))],
                branchArrows: [], frames: [StackFrame(level: 0, address: Address(0x1000), functionName: "kmain")],
                section: nil, includeRelated: true, activePC: Address(0x1000), selectedAddress: nil,
                highlightedSourceLine: nil, highlightedToken: nil, breakpoints: [], registers: [],
                visibleColumns: DisassemblyColumn.defaultVisible, architecture: .x86_64, syntax: .intel,
                mode: .assemblyOnly, capabilities: []
            ),
            onAction: { _ in }
        )
        .frame(width: 900, height: 300)
    }
}
#endif
