import SwiftUI
import DebuggerCore

/// Pure view: renders a `RegistersPanelModel` and reports `RegistersPanelAction`s.
public struct RegistersPanel: View {
    let model: RegistersPanelModel
    @Binding var filter: RegisterGroup?
    let onAction: (RegistersPanelAction) -> Void

    @State private var editing: RegisterRowModel?
    @State private var editHexInput: String = ""

    public init(
        model: RegistersPanelModel,
        filter: Binding<RegisterGroup?>,
        onAction: @escaping (RegistersPanelAction) -> Void
    ) {
        self.model = model
        self._filter = filter
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            RegisterFilterBar(filter: $filter)

            if let flagBar = model.flagBar {
                Divider()
                FlagBitsBar(model: flagBar) { bit in
                    onAction(.toggleFlag(registerName: flagBar.registerName, bit: bit))
                }
            }

            Divider()

            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(model.rows) { row in
                        RegisterRow(row: row) { addr in onAction(.followInHex(addr)) }
                            .onTapGesture { onAction(.select(name: row.name)) }
                            .onTapGesture(count: 2) {
                                editing = row
                                editHexInput = row.rawHex
                            }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .popover(item: $editing) { row in
            RegisterEditPopover(
                name: row.name,
                hexInput: $editHexInput,
                onApply: {
                    onAction(.write(name: row.name, hexValue: editHexInput))
                    editing = nil
                },
                onCancel: { editing = nil }
            )
        }
    }
}

private struct RegisterFilterBar: View {
    @Binding var filter: RegisterGroup?

    private static let options: [(label: String, group: RegisterGroup?)] = [
        ("All", nil), ("GPR", .general), ("Sys", .system),
        ("Flags", .flags), ("SIMD", .simd), ("Seg", .segment)
    ]

    var body: some View {
        HStack(spacing: 6) {
            Text("Registers")
                .font(.headline)
            Spacer()
            Picker("", selection: $filter) {
                ForEach(Self.options, id: \.label) { option in
                    Text(option.label).tag(option.group)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 270)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

/// Clickable flag bits bar (OllyDbg/x64dbg style).
private struct FlagBitsBar: View {
    let model: FlagBarModel
    let onToggle: (FlagBit) -> Void

    var body: some View {
        HStack(spacing: 4) {
            if let el = model.exceptionLevel {
                Text(el)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.25))
                    .foregroundStyle(.purple)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            ForEach(model.bits) { bit in
                Button {
                    onToggle(bit)
                } label: {
                    Text("\(bit.name)=\(bit.isSet ? "1" : "0")")
                        .font(.system(size: 10.5, weight: bit.isSet ? .bold : .regular, design: .monospaced))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(bit.isSet ? Color.orange.opacity(0.25) : Color.secondary.opacity(0.12))
                        .foregroundStyle(bit.isSet ? Color.orange : Color.secondary)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .help("\(bit.description) — Click to toggle")
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}

private struct RegisterRow: View {
    let row: RegisterRowModel
    let onFollow: (Address) -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text(row.name)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(row.group == .system ? Color.purple : Color.cyan)
                .frame(width: 78, alignment: .leading)

            Text(row.displayValue)
                .font(.system(size: 12, weight: row.isChanged ? .bold : .regular, design: .monospaced))
                .foregroundStyle(row.isChanged ? Color.orange : Color.primary)
                .textSelection(.enabled)

            if let note = row.annotation {
                Text(note)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if let addr = row.followAddress {
                Button {
                    onFollow(addr)
                } label: {
                    Image(systemName: "memorychip")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Follow \(row.name) in Hex Dump")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(row.isChanged ? Color.orange.opacity(0.14) : Color.clear)
        .contentShape(Rectangle())
    }
}

private struct RegisterEditPopover: View {
    let name: String
    @Binding var hexInput: String
    let onApply: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Edit Register $\(name)")
                .font(.headline)
            TextField("Hex value", text: $hexInput)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .frame(width: 220)
                .onSubmit(onApply)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Apply", action: onApply)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
    }
}

#if DEBUG
private struct RegistersPanelPreviewHost: View {
    @State private var filter: RegisterGroup? = nil

    var body: some View {
        RegistersPanel(
            model: .make(
                registers: [
                    RegisterValue(number: 0, name: "rax", rawHex: "0x7fff5fbff8a0", group: .general),
                    RegisterValue(number: 1, name: "rbx", rawHex: "0x2a", group: .general, annotation: "42"),
                    RegisterValue(number: 2, name: "rflags", rawHex: "0x246", group: .flags),
                    RegisterValue(number: 3, name: "cr3", rawHex: "0x1ad000", group: .system)
                ],
                changedNames: ["rax"],
                architecture: .x86_64,
                filter: filter
            ),
            filter: $filter,
            onAction: { print($0) }
        )
        .frame(width: 380, height: 300)
    }
}

struct RegistersPanel_Previews: PreviewProvider {
    static var previews: some View { RegistersPanelPreviewHost() }
}
#endif
