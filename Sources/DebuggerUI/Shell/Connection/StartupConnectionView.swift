import SwiftUI
import AppKit
import DebuggerCore

/// Full-window startup launcher shown when disconnected: pick a backend, test, then connect.
///
/// Pure view: edits the draft `config` and reports `ConnectionAction`s.
public struct StartupConnectionView: View {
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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StartupHeader()

                if let message = controls.errorMessage {
                    ConnectionErrorBanner(message: message)
                }

                BackendConnectionForm(model: form, config: $config, onAction: onAction)

                HStack(spacing: 12) {
                    Button { onAction(.test(config)) } label: {
                        TestConnectionLabel(isTesting: controls.isTesting)
                    }
                    .buttonStyle(.bordered)
                    .disabled(controls.isBusy)

                    Spacer()

                    Button { onAction(.connect(config)) } label: {
                        HStack(spacing: 6) {
                            if controls.isConnecting {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "bolt.horizontal.fill")
                            }
                            Text(controls.isConnecting ? "Connecting…" : "Connect")
                        }
                        .padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(controls.isBusy)
                }
            }
            .padding(28)
            .frame(maxWidth: 680)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct StartupHeader: View {
    var body: some View {
        HStack(spacing: 14) {
            if let appIcon = NSApplication.shared.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
            } else {
                Image(systemName: "ladybug.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Color.accentColor)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text("gdb-ui")
                    .font(.largeTitle.bold())
                Text("Select a debugger backend, configure your connection, and test before launching.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}

#if DEBUG
struct StartupConnectionView_Previews: PreviewProvider {
    static var previews: some View {
        let config = TargetConnectionConfig()
        StartupConnectionView(
            form: .make(descriptors: [], config: config,
                        testResult: ConnectionTestResult(success: false, summary: "Connection failed",
                                                         checks: [ConnectionTestCheck(label: "Fixture", passed: false, detail: "not found")])),
            controls: ConnectionControlsModel(status: .error("Timed out"), isTesting: false),
            config: .constant(config),
            onAction: { _ in }
        )
        .frame(width: 800, height: 640)
    }
}
#endif
