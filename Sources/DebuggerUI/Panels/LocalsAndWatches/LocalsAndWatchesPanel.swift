import SwiftUI
import DebuggerCore

/// Pure view: renders a `LocalsAndWatchesPanelModel` and reports `LocalsAndWatchesPanelAction`s.
public struct LocalsAndWatchesPanel: View {
    let model: LocalsAndWatchesPanelModel
    let onAction: (LocalsAndWatchesPanelAction) -> Void

    @State private var watchInput: String = ""
    @State private var evalInput: String = ""

    public init(model: LocalsAndWatchesPanelModel, onAction: @escaping (LocalsAndWatchesPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Locals & Watches")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)

            Divider()

            List {
                Section("Locals") {
                    if model.locals.isEmpty {
                        Text("No local variables in current frame")
                            .foregroundStyle(.secondary)
                            .font(.caption)
                    } else {
                        OutlineGroup(model.locals, children: \.children) { row in
                            VariableRow(row: row, onExpand: { onAction(.expand(id: row.id)) }, onRemove: nil)
                        }
                    }
                }

                Section("Watches") {
                    OutlineGroup(model.watches, children: \.children) { row in
                        VariableRow(
                            row: row,
                            onExpand: { onAction(.expand(id: row.id)) },
                            onRemove: { onAction(.removeWatch(id: row.id)) }
                        )
                    }
                    AddWatchField(text: $watchInput, onSubmit: submitWatch)
                }

                Section("Evaluate Expression") {
                    EvaluateField(
                        text: $evalInput,
                        isEnabled: model.canEvaluate && !evalInput.trimmingCharacters(in: .whitespaces).isEmpty,
                        onSubmit: submitEval
                    )
                    EvaluationResultView(state: model.evaluation)
                }
            }
            .listStyle(.sidebar)
        }
    }

    private func submitWatch() {
        onAction(.addWatch(expression: watchInput))
        watchInput = ""
    }

    private func submitEval() {
        let expr = evalInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expr.isEmpty else { return }
        onAction(.evaluate(expression: expr))
    }
}

private struct VariableRow: View {
    let row: VariableRowModel
    let onExpand: () -> Void
    /// nil for locals; non-nil shows a remove button (watches).
    let onRemove: (() -> Void)?

    var body: some View {
        HStack(spacing: 6) {
            if row.canExpand {
                Button(action: onExpand) {
                    Image(systemName: "chevron.right.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Expand \(row.name) (\(row.childCount) children)")
            }
            Text(row.name)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
            Text("=")
                .foregroundStyle(.secondary)
            Text(row.value)
                .font(.system(size: 12, weight: row.isChanged ? .bold : .regular, design: .monospaced))
                .foregroundStyle(row.isChanged ? Color.orange : Color.green)
                .lineLimit(1)
                .textSelection(.enabled)
            Spacer()
            Text(row.typeName)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let onRemove {
                Button(action: onRemove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove watch")
            }
        }
        .padding(.vertical, 1)
    }
}

private struct AddWatchField: View {
    @Binding var text: String
    let onSubmit: () -> Void

    var body: some View {
        HStack {
            TextField("Add watch expression…", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(onSubmit)
            Button(action: onSubmit) {
                Image(systemName: "plus.circle")
            }
            .buttonStyle(.plain)
        }
    }
}

private struct EvaluateField: View {
    @Binding var text: String
    let isEnabled: Bool
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            TextField("e.g. sizeof(void*), *(int*)$sp…", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit(onSubmit)
            Button(action: onSubmit) {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
        }
    }
}

private struct EvaluationResultView: View {
    let state: EvaluationState

    var body: some View {
        if let res = state.result {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(res.expression) = \(res.value)")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.green)
                    .textSelection(.enabled)
                if let deref = res.dereferencedValue {
                    Text("*\(res.expression) = \(deref)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.orange)
                        .textSelection(.enabled)
                }
                if let addr = res.address {
                    Text("&\(res.expression) = \(addr)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.purple)
                        .textSelection(.enabled)
                }
            }
        } else if state.failed {
            Text("Unable to evaluate expression in current frame")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }
}

#if DEBUG
struct LocalsAndWatchesPanel_Previews: PreviewProvider {
    static var previews: some View {
        LocalsAndWatchesPanel(
            model: .make(
                locals: [
                    VariableNode(id: "v1", name: "count", typeName: "int", value: "42"),
                    VariableNode(id: "v2", name: "task", typeName: "struct task_struct *", value: "0xffff8000012a4000", childCount: 12)
                ],
                watches: [VariableNode(id: "w1", name: "jiffies", typeName: "unsigned long", value: "4294937296")],
                changedNames: ["count"],
                isPaused: true,
                evaluation: EvaluationState(result: EvalResult(expression: "sizeof(void*)", value: "8"), failed: false)
            ),
            onAction: { print($0) }
        )
        .frame(width: 380, height: 420)
    }
}
#endif
