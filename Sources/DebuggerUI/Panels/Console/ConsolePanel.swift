import SwiftUI
import AppKit
import DebuggerCore

/// Pure view: renders a `ConsolePanelModel` and reports `ConsolePanelAction`s.
public struct ConsolePanel: View {
    let model: ConsolePanelModel
    @Binding var filter: ConsoleStreamFilter
    @Binding var prettyPrint: Bool
    let onAction: (ConsolePanelAction) -> Void

    @State private var input: String = ""

    public init(
        model: ConsolePanelModel,
        filter: Binding<ConsoleStreamFilter>,
        prettyPrint: Binding<Bool>,
        onAction: @escaping (ConsolePanelAction) -> Void
    ) {
        self.model = model
        self._filter = filter
        self._prettyPrint = prettyPrint
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            ConsoleToolbar(
                filter: $filter,
                prettyPrint: $prettyPrint,
                onAction: onAction
            )
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            Divider()

            ConsoleLogView(rows: model.rows)

            Divider()

            ConsoleInputBar(input: $input, onSubmit: submit)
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

private struct ConsoleToolbar: View {
    @Binding var filter: ConsoleStreamFilter
    @Binding var prettyPrint: Bool
    let onAction: (ConsolePanelAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $filter) {
                ForEach(ConsoleStreamFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)

            Spacer()
            Toggle("Pretty", isOn: $prettyPrint)
                .toggleStyle(.checkbox)
                .font(.caption)
                .help("Pretty-print structured console & JSON logs")
            Button("Clear") { onAction(.clear) }
                .buttonStyle(.borderless)
                .font(.caption)
        }
    }
}

private struct ConsoleInputBar: View {
    @Binding var input: String
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(ConsolePanelModel.prompt)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(Color.accentColor)
            TextField(ConsolePanelModel.placeholder, text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(onSubmit)
        }
    }
}

#if DEBUG
private struct ConsolePanelPreviewHost: View {
    @State private var filter: ConsoleStreamFilter = .all
    @State private var pretty = true

    var body: some View {
        ConsolePanel(
            model: .make(
                lines: [
                    ConsoleLine(stream: .debugger, text: "(gdb) info registers rip\n"),
                    ConsoleLine(stream: .target, text: "Booting kernel…\n"),
                    ConsoleLine(stream: .log, text: "-> {\"cmd\":\"-exec-continue\"}\n")
                ],
                filter: filter,
                prettyPrint: pretty
            ),
            filter: $filter,
            prettyPrint: $pretty,
            onAction: { print($0) }
        )
        .frame(width: 900, height: 300)
    }
}

struct ConsolePanel_Previews: PreviewProvider {
    static var previews: some View { ConsolePanelPreviewHost() }
}
#endif
