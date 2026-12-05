import SwiftUI
import AppKit
import DebuggerCore

/// Shared form: backend selection, backend-specific configuration, and connection diagnostics.
///
/// Pure view: edits the draft `config`, renders a `ConnectionFormModel`, and reports `ConnectionAction`s.
public struct BackendConnectionForm: View {
    public let model: ConnectionFormModel
    @Binding public var config: TargetConnectionConfig
    public let onAction: (ConnectionAction) -> Void

    // Installed debugger binaries, found when the form appears.
    @State private var detectedGDBBinaries: [String] = []
    @State private var detectedLLDBBinaries: [String] = []

    public init(model: ConnectionFormModel, config: Binding<TargetConnectionConfig>, onAction: @escaping (ConnectionAction) -> Void) {
        self.model = model
        self._config = config
        self.onAction = onAction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // 1. Backend Picker Cards
            VStack(alignment: .leading, spacing: 8) {
                Text("1. Debugger Backend")
                    .font(.headline)

                HStack(spacing: 12) {
                    ForEach(model.backends) { card in
                        Button {
                            config = ConnectionConfigEditor.selectingBackend(card.id, in: config)
                        } label: {
                            BackendCard(card: card)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // 2. Backend-Specific Settings
            VStack(alignment: .leading, spacing: 8) {
                Text("2. Connection Configuration")
                    .font(.headline)

                Form {
                    switch model.section {
                    case .mockFixture:
                        mockSettings
                    case .gdb:
                        if let gdb = model.gdb {
                            gdbSettings(gdb)
                        }
                    case .lldb:
                        lldbSettings
                    case .none:
                        Text("No configuration options available for backend '\(model.backendID)'.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
                .onChange(of: config) { onAction(.clearTestResult) }
            }

            // 3. Test Connection Diagnostic Card
            if let result = model.testResult {
                ConnectionTestResultCard(result: result)
            }
        }
        .onAppear {
            detectedGDBBinaries = GDBPathDetector.discoverInstalledBinaries()
            detectedLLDBBinaries = LLDBPathDetector.discoverInstalledBinaries()
        }
    }

    // MARK: - Backend settings

    private var mockSettings: some View {
        Picker("Mock Kernel Fixture", selection: Binding(
            get: { config.fixtureID },
            set: { config = ConnectionConfigEditor.selectingFixture($0, in: config) }
        )) {
            ForEach(model.fixtureOptions) { option in
                Text(option.title).tag(option.id)
            }
        }
    }

    @ViewBuilder
    private func gdbSettings(_ gdb: GDBSettingsModel) -> some View {
        Picker("Transport", selection: $config.transport) {
            ForEach(gdb.transports) { transport in
                Text(transport.rawValue).tag(transport)
            }
        }

        PathField("GDB Binary Path", path: $config.gdbBinaryPath, detected: detectedGDBBinaries,
                  browse: { pickFile(title: "Select GDB Executable") })

        if gdb.showsSSHTarget {
            TextField("SSH Target (e.g. user@linux-vm)", text: $config.sshTarget)
                .font(.system(size: 12, design: .monospaced))
        }

        HStack {
            TextField("Remote Host", text: $config.host)
                .font(.system(size: 12, design: .monospaced))
            TextField("Port", value: $config.port, format: .number.grouping(.never))
                .font(.system(size: 12, design: .monospaced))
                .frame(width: 100)
        }

        PathField("ELF Symbol File (optional)", path: $config.symbolFilePath,
                  browse: { pickFile(title: "Select ELF Symbol File") })

        Picker("Target Architecture", selection: $config.architecture) {
            ForEach(gdb.architectures) { arch in
                Text(arch.displayName).tag(arch)
            }
        }

        if gdb.showsSyntaxPicker {
            Picker("Disassembly Syntax", selection: $config.disassemblySyntax) {
                ForEach(DisassemblySyntax.allCases) { syntax in
                    Text(syntax.displayName).tag(syntax)
                }
            }
            .pickerStyle(.segmented)
        }

        Toggle("Use extended-remote protocol", isOn: $config.useExtendedRemote)
    }

    @ViewBuilder
    private var lldbSettings: some View {
        PathField("Mach-O Executable (e.g. /path/to/hello)", path: $config.executablePath,
                  browse: { pickFile(title: "Select Mach-O Executable") })

        TextField("Program Arguments (optional)", text: $config.executableArgs)
            .font(.system(size: 12, design: .monospaced))

        PathField("Working Directory (optional)", path: $config.workingDirectory,
                  browse: { pickDirectory(title: "Select Working Directory") })

        PathField("lldb-dap Binary Path", path: $config.lldbBinaryPath, detected: detectedLLDBBinaries,
                  browse: { pickFile(title: "Select lldb-dap Executable") })

        Toggle("Stop on entry (pause before running)", isOn: $config.stopOnEntry)
    }

    // MARK: - Open panels

    private func pickFile(title: String) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }

    private func pickDirectory(title: String) -> String? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        return panel.runModal() == .OK ? panel.url?.path : nil
    }
}

/// A path text field with an optional "Detected" menu and a Browse… button.
private struct PathField: View {
    let title: String
    @Binding var path: String
    let detected: [String]
    let browse: () -> String?

    init(_ title: String, path: Binding<String>, detected: [String] = [], browse: @escaping () -> String?) {
        self.title = title
        self._path = path
        self.detected = detected
        self.browse = browse
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField(title, text: $path)
                .font(.system(size: 12, design: .monospaced))
            if !detected.isEmpty {
                Menu("Detected") {
                    ForEach(detected, id: \.self) { candidate in
                        Button(candidate) { path = candidate }
                    }
                }
                .frame(width: 96)
            }
            Button("Browse…") {
                if let chosen = browse() { path = chosen }
            }
        }
    }
}

private struct BackendCard: View {
    let card: BackendCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: card.iconName)
                    .foregroundStyle(card.isSelected ? Color.accentColor : Color.secondary)
                Text(card.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                if card.isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
            Text(card.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(card.isSelected ? Color.accentColor.opacity(0.14) : Color(nsColor: .controlBackgroundColor))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(card.isSelected ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: card.isSelected ? 1.5 : 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }
}

private struct ConnectionTestResultCard: View {
    let result: ConnectionTestResult

    private var tint: Color { result.success ? .green : .red }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: result.success ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(tint)
                Text(result.summary)
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            ForEach(result.checks) { check in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: check.passed ? "checkmark" : "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(check.passed ? .green : .red)
                        .frame(width: 14)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(check.label)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(check.detail)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
        .padding(12)
        .background(tint.opacity(0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(tint.opacity(0.35))
        )
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
