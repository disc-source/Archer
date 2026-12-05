import SwiftUI
import DebuggerCore

/// Pure view: renders a `BreakpointsPanelModel` and reports `BreakpointsPanelAction`s.
public struct BreakpointsPanel: View {
    let model: BreakpointsPanelModel
    let onAction: (BreakpointsPanelAction) -> Void

    @State private var draft = BreakpointDraft()
    @State private var editing: BreakpointRowModel?
    @State private var editConditionInput: String = ""

    public init(model: BreakpointsPanelModel, onAction: @escaping (BreakpointsPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            AddBreakpointBar(draft: $draft, onSubmit: submitDraft)
                .padding(8)

            Divider()

            List(model.rows) { row in
                BreakpointRow(
                    row: row,
                    onToggle: { onAction(.setEnabled(id: row.id, enabled: $0)) },
                    onEditCondition: {
                        editing = row
                        editConditionInput = row.editableCondition
                    },
                    onRemove: { onAction(.remove(id: row.id)) }
                )
            }
        }
        .popover(item: $editing) { row in
            ConditionEditPopover(
                idLabel: row.idLabel,
                input: $editConditionInput,
                onApply: {
                    onAction(.setCondition(id: row.id, condition: editConditionInput))
                    editing = nil
                },
                onCancel: { editing = nil }
            )
        }
    }

    private func submitDraft() {
        guard let spec = draft.spec else { return }
        onAction(.add(spec))
        draft.reset()
    }
}

private struct AddBreakpointBar: View {
    @Binding var draft: BreakpointDraft
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Picker("", selection: $draft.kind) {
                ForEach(BreakpointKind.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .frame(width: 150)

            TextField("Location (e.g. *0xffff800000102424, kmain, mmu.c:19)", text: $draft.location)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(onSubmit)

            TextField("Condition (optional, e.g. i == 5)", text: $draft.condition)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .frame(maxWidth: 190)
                .onSubmit(onSubmit)

            if draft.showsLogMessage {
                TextField("Log message…", text: $draft.logMessage)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(maxWidth: 160)
                    .onSubmit(onSubmit)
            }

            Button("Add", action: onSubmit)
        }
    }
}

private struct BreakpointRow: View {
    let row: BreakpointRowModel
    let onToggle: (Bool) -> Void
    let onEditCondition: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Toggle("", isOn: Binding(get: { row.isEnabled }, set: onToggle))
                .labelsHidden()

            Text(row.idLabel)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
            Text(row.kind.rawValue)
                .font(.caption2.bold())
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(row.isHardware ? Color.purple.opacity(0.2) : Color.red.opacity(0.2))
                .clipShape(RoundedRectangle(cornerRadius: 4))

            Text(row.title)
                .font(.system(size: 12, weight: .medium, design: .monospaced))

            if let addr = row.addressText {
                Text(addr)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            if let badge = row.conditionBadge {
                Text(badge)
                    .font(.system(size: 10.5, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Color.orange.opacity(0.18))
                    .foregroundStyle(.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            if let log = row.logText {
                Text(log)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.cyan)
                    .lineLimit(1)
            }
            Spacer()
            Text(row.hitsText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Button(action: onEditCondition) {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.borderless)
            .help("Edit Breakpoint Condition")
            Button(role: .destructive, action: onRemove) {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
        }
    }
}

private struct ConditionEditPopover: View {
    let idLabel: String
    @Binding var input: String
    let onApply: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Condition for Breakpoint \(idLabel)")
                .font(.headline)
            TextField("Condition (leave empty to clear)", text: $input)
                .font(.system(.body, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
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
struct BreakpointsPanel_Previews: PreviewProvider {
    static var previews: some View {
        BreakpointsPanel(
            model: .make(breakpoints: [
                Breakpoint(id: "1", kind: .hardware, address: Address(0xffff_8000_0010_2424), symbol: "kmain",
                           originalLocation: "kmain", condition: "i == 5", hitCount: 3),
                Breakpoint(id: "2", kind: .logpoint, originalLocation: "mmu.c:19", enabled: false, logMessage: "map {va}")
            ]),
            onAction: { print($0) }
        )
        .frame(width: 820, height: 240)
    }
}
#endif
