import SwiftUI
import AppKit
import DebuggerCore

/// Full-window startup launcher shown when disconnected.
///
/// A sidebar for getting to a target fast (open or drop a file, or pick a recent one) beside the
/// backend settings, with Test and Connect pinned at the bottom so they are always in reach.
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
        HStack(spacing: 0) {
            StartupSidebar(recents: form.recents, onAction: onAction)
                .frame(width: 290)
            Divider()
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        if let message = controls.errorMessage {
                            ConnectionErrorBanner(message: message)
                        }
                        BackendConnectionForm(model: form, config: $config, onAction: onAction)
                    }
                    .padding(.horizontal, 32)
                    .padding(.vertical, 28)
                    .frame(maxWidth: 780, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                Divider()
                actionBar
            }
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
                DropOverlay()
            }
        }
    }

    private var actionBar: some View {
        HStack(spacing: 12) {
            Button { onAction(.test(config)) } label: {
                TestConnectionLabel(isTesting: controls.isTesting)
            }
            .disabled(controls.isBusy)

            Spacer()

            Button { onAction(.connect(config)) } label: {
                HStack(spacing: 6) {
                    if controls.isConnecting {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "play.fill")
                    }
                    Text(controls.isConnecting ? "Connecting…" : "Connect")
                }
                .frame(minWidth: 110)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(controls.isBusy)
        }
        .controlSize(.large)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.bar)
    }
}

// MARK: - Sidebar

/// App identity, Open…, and the Recent list.
private struct StartupSidebar: View {
    let recents: [RecentTargetModel]
    let onAction: (ConnectionAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 26)
                .padding(.bottom, 18)

            Button {
                if let path = pickFile() { onAction(.openFile(path)) }
            } label: {
                Label("Open Program…", systemImage: "folder")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .keyboardShortcut("o")
            .help("Choose a program or symbol file; the backend that debugs it is picked for you")
            .padding(.horizontal, 18)

            Text("Recent")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .padding(.horizontal, 18)
                .padding(.top, 22)
                .padding(.bottom, 6)

            if recents.isEmpty {
                Text("Targets you connect to show up here.")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 18)
                Spacer(minLength: 0)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(recents) { recent in
                            RecentRow(recent: recent) { onAction(.openRecent(recent.id)) }
                        }
                    }
                    .padding(.horizontal, 10)
                }
            }

            DropHint()
                .padding(14)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.primary.opacity(0.04))
    }

    private var header: some View {
        HStack(spacing: 12) {
            if let appIcon = NSApplication.shared.applicationIconImage {
                Image(nsImage: appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Archer")
                    .font(.system(size: 22, weight: .bold))
                Text("Choose a target to debug")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func pickFile() -> String? {
        let panel = NSOpenPanel()
        panel.title = "Choose a program or symbol file"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

/// One target connected to before; picking it restores its whole configuration.
private struct RecentRow: View {
    let recent: RecentTargetModel
    let onOpen: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onOpen) {
            HStack(spacing: 10) {
                Image(systemName: recent.state == .missing ? "questionmark.square.dashed" : recent.backendIcon)
                    .font(.system(size: 14))
                    .foregroundStyle(recent.isCurrent ? Color.accentColor : Color.secondary)
                    .frame(width: 20)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        Text(recent.fileName)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        switch recent.state {
                        case .missing: Badge(text: "missing", color: .red)
                        case .rebuilt: Badge(text: "rebuilt", color: .blue)
                        case .unchanged: EmptyView()
                        }
                    }
                    Text(recent.directory)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(recent.isCurrent ? Color.accentColor.opacity(0.15)
                          : isHovered ? Color.primary.opacity(0.06) : .clear)
            )
            .contentShape(Rectangle())
            .opacity(recent.state == .missing ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help("\(recent.directory)/\(recent.fileName) · \(recent.backendName)")
        .accessibilityLabel("\(recent.fileName), \(recent.directory), \(recent.backendName)")
        .accessibilityAddTraits(recent.isCurrent ? .isSelected : [])
    }
}

private struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9.5, weight: .semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(Capsule().fill(color.opacity(0.15)))
            .foregroundStyle(color)
    }
}

/// A standing reminder that files can be dropped on the window.
private struct DropHint: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "arrow.down.doc")
                .font(.system(size: 18))
            Text("Drop a program or symbol file\nanywhere to debug it")
                .font(.system(size: 11))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
        )
        .accessibilityElement(children: .combine)
    }
}

private struct DropOverlay: View {
    var body: some View {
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
        .frame(width: 1100, height: 720)
    }
}
#endif
