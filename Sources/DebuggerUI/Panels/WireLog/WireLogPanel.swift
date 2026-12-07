import SwiftUI
import DebuggerCore

/// Pure view: renders a `WireLogPanelModel` and reports `WireLogPanelAction`s. Read-only:
/// commands go through the debugger tab.
public struct WireLogPanel: View {
    let model: WireLogPanelModel
    @Binding var prettyPrint: Bool
    let onAction: (WireLogPanelAction) -> Void

    public init(model: WireLogPanelModel, prettyPrint: Binding<Bool>, onAction: @escaping (WireLogPanelAction) -> Void) {
        self.model = model
        self._prettyPrint = prettyPrint
        self.onAction = onAction
    }

    public var body: some View {
        if model.isAvailable {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Spacer()
                    Toggle("Pretty", isOn: $prettyPrint)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                        .help("Pretty-print MI records and DAP JSON")
                    Button("Clear") { onAction(.clear) }
                        .buttonStyle(.borderless)
                        .font(.caption)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)

                Divider()

                ConsoleLogView(rows: model.rows)
            }
        } else {
            Text(WireLogPanelModel.unavailableMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

#if DEBUG
private struct WireLogPanelPreviewHost: View {
    @State private var pretty = true

    var body: some View {
        WireLogPanel(
            model: .make(
                lines: [
                    ConsoleLine(stream: .wire, text: "[MI3 >>>] 12-exec-continue\n"),
                    ConsoleLine(stream: .wire, text: "[MI3 <<<] 12^running\n"),
                ],
                capabilities: [.wireTrafficLog],
                prettyPrint: pretty
            ),
            prettyPrint: $pretty,
            onAction: { _ in }
        )
        .frame(width: 900, height: 300)
    }
}

struct WireLogPanel_Previews: PreviewProvider {
    static var previews: some View {
        WireLogPanelPreviewHost()
    }
}
#endif
