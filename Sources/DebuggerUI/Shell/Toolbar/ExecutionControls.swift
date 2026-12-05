import SwiftUI
import DebuggerCore

/// Pause/Continue, Stop, and source/instruction step buttons.
struct ExecutionControls: View {
    let model: ExecutionControlsModel
    let onAction: (ToolbarAction) -> Void

    var body: some View {
        HStack(spacing: 6) {
            if model.isRunning {
                Button { onAction(.interrupt) } label: {
                    Image(systemName: "pause.fill")
                }
                .help("Pause Execution")
            } else {
                Button { onAction(.continue) } label: {
                    Image(systemName: model.continueIsRestart ? "arrow.clockwise" : "play.fill")
                        .foregroundStyle(.green)
                }
                .disabled(!model.canContinue)
                .help(model.continueIsRestart ? "Restart Target (F9)" : "Continue (F9)")
            }

            Button { onAction(.stop) } label: {
                Image(systemName: "stop.fill")
                    .foregroundStyle(model.canStop ? Color.red : Color.secondary)
            }
            .disabled(!model.canStop)
            .help("Stop Debugging & Return to Connection Page")

            Divider().frame(height: 16)

            stepButton("arrow.uturn.right", .stepOver(.sourceLine), help: "Step Over Source Line (F8)")
            stepButton("arrow.down.to.line", .stepInto(.sourceLine), help: "Step Into Source Line (F7)")
            stepButton("arrow.up.to.line", .stepOut, help: "Step Out (⇧F8)")

            Divider().frame(height: 16)

            instructionButton("ni", .stepOver(.instruction), help: "Step Over Instruction (⌥F8)")
            instructionButton("si", .stepInto(.instruction), help: "Step Into Instruction (⌥F7)")
        }
    }

    private func stepButton(_ symbol: String, _ action: ToolbarAction, help: String) -> some View {
        Button { onAction(action) } label: {
            Image(systemName: symbol)
        }
        .disabled(!model.canStep)
        .help(help)
    }

    private func instructionButton(_ title: String, _ action: ToolbarAction, help: String) -> some View {
        Button(title) { onAction(action) }
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .disabled(!model.canStep)
            .help(help)
    }
}
