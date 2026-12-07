import SwiftUI
import DebuggerCore

/// Pure view: renders a `ConsolePanelModel` (the debugged program's output) and reports
/// `ConsolePanelAction`s. Commands to the debugger go through its own tab.
public struct ConsolePanel: View {
    let model: ConsolePanelModel
    let onAction: (ConsolePanelAction) -> Void

    public init(model: ConsolePanelModel, onAction: @escaping (ConsolePanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer()
                Button("Clear") { onAction(.clear) }
                    .buttonStyle(.borderless)
                    .font(.caption)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            Divider()

            if model.rows.isEmpty {
                Text(ConsolePanelModel.emptyMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(ConsoleTheme.background)
            } else {
                ConsoleLogView(rows: model.rows)
            }
        }
    }
}

#if DEBUG
struct ConsolePanel_Previews: PreviewProvider {
    static var previews: some View {
        ConsolePanel(
            model: .make(lines: [
                ConsoleLine(stream: .target, text: "Hello from the target\n"),
                ConsoleLine(stream: .target, text: "error: something went wrong\n"),
            ]),
            onAction: { _ in }
        )
        .frame(width: 900, height: 300)
    }
}
#endif
