import SwiftUI
import DebuggerCore

/// Pure view: renders a `QemuMonitorPanelModel` and reports `QemuMonitorPanelAction`s.
public struct QemuMonitorPanel: View {
    let model: QemuMonitorPanelModel
    let onAction: (QemuMonitorPanelAction) -> Void

    @State private var input: String = ""

    public init(model: QemuMonitorPanelModel, onAction: @escaping (QemuMonitorPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        if model.isAvailable {
            VStack(spacing: 0) {
                MonitorToolbar(shortcuts: model.shortcuts, canExecute: model.canExecute, onAction: onAction)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)

                Divider()

                ConsoleLogView(rows: model.rows)

                Divider()

                MonitorInputBar(input: $input, enabled: model.canExecute, onSubmit: submit)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
        } else {
            Text(QemuMonitorPanelModel.unavailableMessage)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func submit() {
        let cmd = input
        input = ""
        onAction(.execute(command: cmd))
    }
}

private struct MonitorToolbar: View {
    let shortcuts: [String]
    let canExecute: Bool
    let onAction: (QemuMonitorPanelAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(shortcuts, id: \.self) { cmd in
                Button(cmd) { onAction(.execute(command: cmd)) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(!canExecute)
            }
            Spacer()
            Button("Clear") { onAction(.clear) }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

private struct MonitorInputBar: View {
    @Binding var input: String
    let enabled: Bool
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(QemuMonitorPanelModel.prompt)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.purple)
            TextField(QemuMonitorPanelModel.placeholder, text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .disabled(!enabled)
                .onSubmit(onSubmit)
        }
    }
}

#if DEBUG
struct QemuMonitorPanel_Previews: PreviewProvider {
    static var previews: some View {
        QemuMonitorPanel(
            model: .make(
                lines: [
                    ConsoleLine(stream: .monitor, text: "(qemu) info mem\n"),
                    ConsoleLine(stream: .monitor, text: "0000000000400000-0000000000401000 0000000000001000 -r-\n"),
                ],
                capabilities: [.monitorCommands],
                status: .running
            ),
            onAction: { print($0) }
        )
        .frame(width: 900, height: 300)
    }
}
#endif
