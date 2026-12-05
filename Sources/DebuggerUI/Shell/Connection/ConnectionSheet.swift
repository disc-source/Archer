import SwiftUI
import DebuggerCore

/// Modal sheet for switching backends or reconnecting while a workspace is open (Cmd+Shift+C).
///
/// Pure view: edits the draft `config` and reports `ConnectionAction`s.
public struct ConnectionSheet: View {
    public let form: ConnectionFormModel
    public let controls: ConnectionControlsModel
    @Binding public var config: TargetConnectionConfig
    public let onAction: (ConnectionAction) -> Void

    public init(form: ConnectionFormModel, controls: ConnectionControlsModel, config: Binding<TargetConnectionConfig>,
                onAction: @escaping (ConnectionAction) -> Void) {
        self.form = form
        self.controls = controls
        self._config = config
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Backend & Connection Configuration")
                .font(.title2.bold())

            ScrollView {
                BackendConnectionForm(model: form, config: $config, onAction: onAction)
            }
            .frame(maxHeight: 460)

            HStack(spacing: 10) {
                Button { onAction(.test(config)) } label: {
                    TestConnectionLabel(isTesting: controls.isTesting)
                }
                .disabled(controls.isBusy)

                if controls.canDisconnect {
                    Button("Disconnect", role: .destructive) { onAction(.disconnect) }
                }

                Spacer()

                Button("Cancel") { onAction(.dismiss) }

                Button("Connect") { onAction(.connect(config)) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(controls.isBusy)
            }
        }
        .padding(20)
        .frame(width: 600)
    }
}

#if DEBUG
struct ConnectionSheet_Previews: PreviewProvider {
    static var previews: some View {
        let config = TargetConnectionConfig()
        ConnectionSheet(
            form: .make(descriptors: [], config: config, testResult: nil),
            controls: ConnectionControlsModel(status: .running, isTesting: true),
            config: .constant(config),
            onAction: { _ in }
        )
    }
}
#endif
