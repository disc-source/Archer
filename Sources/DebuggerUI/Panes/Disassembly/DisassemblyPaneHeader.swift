import SwiftUI
import DebuggerCore

/// Title, function badge, Context / PC buttons, syntax & mode pickers, and Columns popover.
struct DisassemblyPaneHeader: View {
    let model: DisassemblyPaneModel
    let onAction: (DisassemblyPaneAction) -> Void

    @State private var isColumnsPopoverPresented = false

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "chevron.left.forwardslash.chevron.right")
                .foregroundStyle(.secondary)
            Text("Disassembly")
                .font(.system(size: 12, weight: .semibold))
            if let section = model.section {
                HStack(spacing: 6) {
                    Text(section.name)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    Text(section.rangeText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Button {
                        onAction(.closeSection)
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Back to the listing around the selection")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(Color.accentColor.opacity(0.16))
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .lineLimit(1)
                .help("Disassembling all of \(section.name) (\(section.rangeText))")
            }
            if let fn = model.functionName {
                Text(fn)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Color.secondary.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .lineLimit(1)
            }
            Spacer()

            Button {
                onAction(.toggleRelated)
            } label: {
                Label("Context", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .tint(model.includeRelated ? .accentColor : .secondary)
            .controlSize(.small)
            .help("Load all branch and call related instructions in current context")

            if let pc = model.pc {
                Button {
                    onAction(.jumpTo(pc))
                } label: {
                    Label("PC", systemImage: "scope")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Jump back to active Program Counter (\(pc.shortHex))")
            }

            if model.showsSyntaxPicker {
                Picker("", selection: Binding(
                    get: { model.syntax },
                    set: { onAction(.setSyntax($0)) }
                )) {
                    ForEach(DisassemblySyntax.allCases) { syn in
                        Text(syn.displayName).tag(syn)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 110)
                .help("Switch x86 Disassembly Syntax (Intel / AT&T)")
            }

            Picker("", selection: Binding(
                get: { model.mode },
                set: { onAction(.setMode($0)) }
            )) {
                ForEach(DisassemblyMode.allCases) { m in
                    Text(m.rawValue).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 150)

            Button {
                isColumnsPopoverPresented.toggle()
            } label: {
                Label("Columns", systemImage: "tablecells")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Configure visible disassembly columns")
            .popover(isPresented: $isColumnsPopoverPresented, arrowEdge: .bottom) {
                DisassemblyColumnsPopover(items: model.columnItems, onAction: onAction)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
