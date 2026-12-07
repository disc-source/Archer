import SwiftUI
import AppKit
import DebuggerCore

/// Pure view: renders a `DebuggerPanelModel` and reports `DebuggerPanelAction`s.
public struct DebuggerPanel: View {
    let model: DebuggerPanelModel
    @Binding var filter: DebuggerStreamFilter
    @Binding var prettyPrint: Bool
    let onAction: (DebuggerPanelAction) -> Void

    @State private var input: String = ""

    public init(
        model: DebuggerPanelModel,
        filter: Binding<DebuggerStreamFilter>,
        prettyPrint: Binding<Bool>,
        onAction: @escaping (DebuggerPanelAction) -> Void
    ) {
        self.model = model
        self._filter = filter
        self._prettyPrint = prettyPrint
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            DebuggerToolbar(
                filter: $filter,
                prettyPrint: $prettyPrint,
                onAction: onAction
            )
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            Divider()

            ConsoleLogView(rows: model.rows)

            Divider()

            DebuggerInputBar(prompt: model.prompt, placeholder: model.placeholder, input: $input, onSubmit: submit)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        }
    }

    private func submit() {
        let cmd = input
        input = ""
        onAction(.execute(command: cmd))
    }
}

private struct DebuggerToolbar: View {
    @Binding var filter: DebuggerStreamFilter
    @Binding var prettyPrint: Bool
    let onAction: (DebuggerPanelAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $filter) {
                ForEach(DebuggerStreamFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            Spacer()
            Toggle("Pretty", isOn: $prettyPrint)
                .toggleStyle(.checkbox)
                .font(.caption)
                .help("Pretty-print structured debugger output & JSON logs")
            Button("Clear") { onAction(.clear) }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

private struct DebuggerInputBar: View {
    let prompt: String
    let placeholder: String
    @Binding var input: String
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(prompt)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.accentColor)
            TextField(placeholder, text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(onSubmit)
        }
    }
}

#if DEBUG
private struct DebuggerPanelPreviewHost: View {
    @State private var filter: DebuggerStreamFilter = .all
    @State private var pretty = true

    var body: some View {
        DebuggerPanel(
            model: .make(
                lines: [
                    ConsoleLine(stream: .debugger, text: "(gdb) info registers rip\n"),
                    ConsoleLine(stream: .debugger, text: "rip  0xffff800000100000\n"),
                    ConsoleLine(stream: .log, text: "Loaded symbols: kernel.elf\n")
                ],
                filter: filter,
                prettyPrint: pretty,
                debuggerName: "GDB"
            ),
            filter: $filter,
            prettyPrint: $pretty,
            onAction: { _ in }
        )
        .frame(width: 900, height: 300)
    }
}

struct DebuggerPanel_Previews: PreviewProvider {
    static var previews: some View { DebuggerPanelPreviewHost() }
}
#endif
