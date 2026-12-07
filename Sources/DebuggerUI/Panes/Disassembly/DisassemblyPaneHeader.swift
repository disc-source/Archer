import SwiftUI

/// Title, function badge, Context / PC buttons, syntax & mode pickers, and Columns popover.
struct DisassemblyPaneHeader: View {
    let model: DisassemblyHeaderViewModel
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
                .help(section.help)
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

            if let jump = model.jumpToPC {
                Button {
                    onAction(jump.action)
                } label: {
                    Label("PC", systemImage: "scope")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(jump.help)
            }

            if let syntax = model.syntaxPicker {
                segmented(syntax)
                .frame(width: 110)
                .help("Switch x86 Disassembly Syntax (Intel / AT&T)")
            }

            segmented(model.modePicker)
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

    private func segmented(_ choice: DisassemblyHeaderViewModel.Choice) -> some View {
        Picker("", selection: Binding(
            get: { choice.selectedID },
            set: { id in choice.action(for: id).map(onAction) }
        )) {
            ForEach(choice.options) { option in
                Text(option.title).tag(option.id)
            }
        }
        .pickerStyle(.segmented)
    }
}
