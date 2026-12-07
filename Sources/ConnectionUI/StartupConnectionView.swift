import SwiftUI
import DebuggerCore

/// Full-window startup launcher shown when disconnected: pick a backend, test, then connect.
///
/// Pure view: edits the draft `config` and reports `ConnectionAction`s.
public struct StartupConnectionView: View {
    public let form: ConnectionFormModel
    public let controls: ConnectionControlsModel
    @Binding public var config: TargetConnectionConfig
    public let onAction: (ConnectionAction) -> Void
    @State private var isDropTargeted = false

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

                if !form.recents.isEmpty {
                    RecentTargetsList(recents: form.recents, onOpen: { onAction(.openRecent($0)) })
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
        // Drop a program or symbol file anywhere: the backend that debugs it is picked.
        .dropDestination(for: URL.self) { urls, _ in
            guard let url = urls.first(where: \.isFileURL) else { return false }
            onAction(.openFile(url.path))
            return true
        } isTargeted: { isDropTargeted = $0 }
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 6]))
                    .background(Color.accentColor.opacity(0.06))
                    .overlay {
                        Label("Drop a program or symbol file to debug it", systemImage: "arrow.down.doc")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The targets connected to before; picking one restores its whole configuration.
private struct RecentTargetsList: View {
    let recents: [RecentTargetModel]
    let onOpen: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent")
                .font(.headline)
            VStack(spacing: 0) {
                ForEach(recents) { recent in
                    Button { onOpen(recent.id) } label: { row(recent) }
                        .buttonStyle(.plain)
                    if recent.id != recents.last?.id {
                        Divider()
                    }
                }
            }
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25)))
        }
    }

    private func row(_ recent: RecentTargetModel) -> some View {
        HStack(spacing: 8) {
            Image(systemName: recent.state == .missing ? "questionmark.square.dashed" : "doc")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(recent.fileName)
                .font(.system(size: 12, weight: recent.isCurrent ? .semibold : .regular, design: .monospaced))
            Text(recent.detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.head)
            Spacer()
            switch recent.state {
            case .missing:
                badge("missing", color: .red)
            case .rebuilt:
                badge("rebuilt", color: .blue)
            case .unchanged:
                EmptyView()
            }
            if recent.isCurrent {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel("Current")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .opacity(recent.state == .missing ? 0.55 : 1)
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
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
                Text("Archer")
                    .font(.largeTitle.bold())
                Text("Select a debugger backend, configure your connection, and test before launching. Or drop a program here.")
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
