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
    @State private var mode: ConsoleInputMode = .debugger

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
                mode: $mode,
                filter: $filter,
                prettyPrint: $prettyPrint,
                monitorShortcuts: model.monitorShortcuts,
                onAction: onAction
            )
            .padding(.horizontal, 10)
            .padding(.vertical, 5)

            Divider()

            ConsoleLog(rows: model.rows)

            Divider()

            ConsoleInputBar(mode: mode, input: $input, onSubmit: submit)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
        }
    }

    private func submit() {
        let cmd = input
        input = ""
        onAction(.execute(command: cmd, mode: mode))
    }
}

private struct ConsoleToolbar: View {
    @Binding var mode: ConsoleInputMode
    @Binding var filter: ConsoleStreamFilter
    @Binding var prettyPrint: Bool
    let monitorShortcuts: [String]
    let onAction: (ConsolePanelAction) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $mode) {
                ForEach(ConsoleInputMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 220)

            Picker("", selection: $filter) {
                ForEach(ConsoleStreamFilter.allCases) { f in
                    Text(f.rawValue).tag(f)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 260)

            ForEach(monitorShortcuts, id: \.self) { cmd in
                Button(cmd) { onAction(.execute(command: cmd, mode: .monitor)) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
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

private struct ConsoleLog: View {
    let rows: [ConsoleRowModel]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(rows) { row in
                        Text(ConsoleTheme.attributedText(from: row.spans))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 2)
                            .padding(.horizontal, 6)
                            .background(ConsoleTheme.rowBackground(for: row.stream))
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                            .id(row.id)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
            }
            .background(ConsoleTheme.background)
            .onChange(of: rows.last?.id) { _, lastID in
                if let lastID {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }
}

private struct ConsoleInputBar: View {
    let mode: ConsoleInputMode
    @Binding var input: String
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(mode.prompt)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(mode == .monitor ? Color.purple : Color.accentColor)
            TextField(mode.placeholder, text: $input)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(onSubmit)
        }
    }
}

/// Console colors and token styling.
private enum ConsoleTheme {
    static let background = Color(nsColor: NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0))

    static func rowBackground(for stream: ConsoleStream) -> Color {
        switch stream {
        case .log:      return Color.white.opacity(0.025)
        case .monitor:  return Color.purple.opacity(0.06)
        case .target:   return Color.green.opacity(0.05)
        case .debugger: return Color.clear
        }
    }

    static func attributedText(from spans: [StyledLogSpan]) -> AttributedString {
        var result = AttributedString()
        for span in spans {
            var part = AttributedString(span.text)
            part.font = .system(size: 11.5, weight: fontWeight(for: span.kind), design: .monospaced)
            part.foregroundColor = color(for: span.kind)
            result.append(part)
        }
        return result
    }

    static func fontWeight(for kind: LogTokenKind) -> Font.Weight {
        switch kind {
        case .badgeDebugger, .badgeMonitor, .badgeTarget, .badgeSystem,
             .directionOut, .directionIn, .directionErr, .prompt, .command,
             .statusOK, .statusWarn, .statusError:
            return .semibold
        default:
            return .regular
        }
    }

    static func color(for kind: LogTokenKind) -> Color {
        switch kind {
        case .plain:         return Color(white: 0.88)
        case .timestamp:     return Color(white: 0.48)
        case .badgeDebugger: return Color(red: 0.35, green: 0.82, blue: 0.96)
        case .badgeMonitor:  return Color(red: 0.72, green: 0.58, blue: 0.98)
        case .badgeTarget:   return Color(red: 0.45, green: 0.86, blue: 0.52)
        case .badgeSystem:   return Color(red: 0.96, green: 0.76, blue: 0.36)
        case .directionOut:  return Color(red: 0.45, green: 0.72, blue: 1.00)
        case .directionIn:   return Color(red: 0.42, green: 0.88, blue: 0.56)
        case .directionErr:  return Color(red: 1.00, green: 0.42, blue: 0.42)
        case .prompt:        return Color(red: 0.38, green: 0.84, blue: 0.98)
        case .command:       return Color.white
        case .statusOK:      return Color(red: 0.38, green: 0.88, blue: 0.50)
        case .statusWarn:    return Color(red: 0.98, green: 0.75, blue: 0.30)
        case .statusError:   return Color(red: 1.00, green: 0.44, blue: 0.44)
        case .key:           return Color(red: 0.46, green: 0.82, blue: 0.94)
        case .string:        return Color(red: 0.56, green: 0.86, blue: 0.58)
        case .number:        return Color(red: 0.84, green: 0.64, blue: 0.98)
        case .address:       return Color(red: 0.98, green: 0.84, blue: 0.44)
        case .boolean:       return Color(red: 0.52, green: 0.74, blue: 1.00)
        case .nullValue:     return Color(white: 0.52)
        case .punctuation:   return Color(white: 0.50)
        case .dimmed:        return Color(white: 0.64)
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
                    ConsoleLine(stream: .monitor, text: "(qemu) info mem\n"),
                    ConsoleLine(stream: .log, text: "-> {\"cmd\":\"-exec-continue\"}\n")
                ],
                filter: filter,
                prettyPrint: pretty,
                supportsMonitor: true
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
