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

    // Candidates for path fields that detect them (e.g. installed debuggers), by field key.
    @State private var detectedPaths: [String: [String]] = [:]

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

                HStack(alignment: .top, spacing: 12) {
                    ForEach(model.backends) { card in
                        Button {
                            config = ConnectionConfigEditor.selectingBackend(card.id, in: config)
                        } label: {
                            BackendCard(card: card)
                        }
                        .buttonStyle(.plain)
                    }
                }
                // Cards share the tallest card's height.
                .fixedSize(horizontal: false, vertical: true)
            }

            // 2. Backend-Specific Settings
            VStack(alignment: .leading, spacing: 8) {
                Text("2. Connection Configuration")
                    .font(.headline)

                Form {
                    if model.rows.isEmpty {
                        Text("No configuration options available for backend '\(model.backendID)'.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.rows) { row in
                        if row.fields.count == 1, let field = row.fields.first {
                            control(for: field, inRow: false)
                        } else {
                            HStack {
                                ForEach(row.fields) { field in
                                    control(for: field, inRow: true)
                                }
                            }
                        }
                    }
                }
                .formStyle(.grouped)
                .onChange(of: config) { onAction(.clearTestResult) }
            }

            // What the picked file gives a session, before connecting
            if let insight = model.insight {
                TargetInsightCard(insight: insight, config: $config, onAction: onAction)
            }

            // 3. Diagnostics: target details fetched by a refresh button, then Test Connection
            if let details = model.details.result {
                ConnectionTestResultCard(result: details)
            }
            if let result = model.testResult {
                ConnectionTestResultCard(result: result)
            }
        }
        .task(id: model.backendID) {
            detectPaths()
        }
    }

    // MARK: - Backend settings

    @ViewBuilder
    private func control(for field: ConnectionField, inRow: Bool) -> some View {
        if let refresh = field.refresh {
            HStack(spacing: 6) {
                baseControl(for: field, inRow: inRow)
                refreshButton(refresh, for: field)
            }
        } else {
            baseControl(for: field, inRow: inRow)
        }
    }

    @ViewBuilder
    private func refreshButton(_ refresh: ConnectionRefresh, for field: ConnectionField) -> some View {
        switch refresh {
        case .derivations:
            Button {
                config = ConnectionConfigEditor.applyingDerivations(of: field, in: config, overwrite: true)
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Refresh the working directory and dSYM from this file")
        case .remoteDetails:
            if model.details.isFetching {
                ProgressView().controlSize(.small)
            } else {
                Button {
                    onAction(.fetchDetails(config))
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled(!model.details.canFetch)
                .help(model.details.canFetch
                      ? "Ask the target for its executable and working directory. QEMU stays paused; a gdbserver started with --once exits when this probe disconnects."
                      : "Disconnect the session first: the stub serves one debugger at a time")
            }
        }
    }

    @ViewBuilder
    private func baseControl(for field: ConnectionField, inRow: Bool) -> some View {
        switch field.kind {
        case .text:
            TextField(field.label, text: stringBinding(field))
                .font(.system(size: 12, design: .monospaced))
        case .number:
            TextField(field.label, value: intBinding(field), format: .number.grouping(.never))
                .font(.system(size: 12, design: .monospaced))
                .frame(width: inRow ? 100 : nil)
        case .toggle:
            Toggle(field.label, isOn: boolBinding(field))
        case .choice(let choices, let segmented):
            let picker = Picker(field.label, selection: stringBinding(field)) {
                ForEach(choices) { choice in
                    Text(choice.title).tag(choice.value)
                }
            }
            if segmented {
                picker.pickerStyle(.segmented)
            } else {
                picker
            }
        case .path(let spec):
            PathField(field.label, path: stringBinding(field), detected: detectedPaths[field.key] ?? [],
                      issue: model.pathIssues[field.key],
                      browse: { pick(spec) },
                      onPicked: { config = ConnectionConfigEditor.applyingDerivations(of: field, in: config, overwrite: false) })
        }
    }

    private func set(_ field: ConnectionField, _ value: ConnectionValue) {
        config.set(field, to: value)
    }

    private func stringBinding(_ field: ConnectionField) -> Binding<String> {
        Binding(get: { config.value(field).string ?? "" }, set: { set(field, .string($0)) })
    }

    private func intBinding(_ field: ConnectionField) -> Binding<Int> {
        Binding(get: { config.value(field).int ?? 0 }, set: { set(field, .int($0)) })
    }

    private func boolBinding(_ field: ConnectionField) -> Binding<Bool> {
        Binding(get: { config.value(field).bool ?? false }, set: { set(field, .bool($0)) })
    }

    private func detectPaths() {
        for field in model.rows.flatMap(\.fields) {
            if case .path(let spec) = field.kind, let detect = spec.detect, detectedPaths[field.key] == nil {
                detectedPaths[field.key] = detect()
            }
        }
    }

    // MARK: - Open panel

    private func pick(_ spec: ConnectionPathSpec) -> String? {
        let panel = NSOpenPanel()
        panel.title = spec.browseTitle
        panel.canChooseFiles = spec.selects != .directory
        panel.canChooseDirectories = spec.selects != .file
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
    let issue: PathIssue?
    let browse: () -> String?
    /// Runs after a path is chosen from Browse… or the Detected menu (not while typing).
    let onPicked: () -> Void

    init(_ title: String, path: Binding<String>, detected: [String] = [], issue: PathIssue? = nil,
         browse: @escaping () -> String?, onPicked: @escaping () -> Void = {}) {
        self.title = title
        self._path = path
        self.detected = detected
        self.issue = issue
        self.browse = browse
        self.onPicked = onPicked
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 3) {
            fieldRow
            if let issue {
                Label(issue.message, systemImage: PathIssueStyle.symbol(issue.severity))
                    .font(.caption)
                    .foregroundStyle(PathIssueStyle.color(issue.severity))
                    .accessibilityLabel("\(issue.severity == .error ? "Error" : "Warning"): \(issue.message)")
            }
        }
    }

    private var fieldRow: some View {
        HStack(spacing: 6) {
            TextField(title, text: $path)
                .font(.system(size: 12, design: .monospaced))
            if let issue {
                Image(systemName: PathIssueStyle.symbol(issue.severity))
                    .foregroundStyle(PathIssueStyle.color(issue.severity))
                    .help(issue.message)
                    .accessibilityHidden(true)
            }
            if !detected.isEmpty {
                Menu("Detected") {
                    ForEach(detected, id: \.self) { candidate in
                        Button(candidate) {
                            path = candidate
                            onPicked()
                        }
                    }
                }
                .frame(width: 96)
            }
            Button("Browse…") {
                if let chosen = browse() {
                    path = chosen
                    onPicked()
                }
            }
        }
    }
}

/// Icon and tint for a path problem.
private enum PathIssueStyle {
    static func symbol(_ severity: PathIssue.Severity) -> String {
        switch severity {
        case .error: "xmark.octagon.fill"
        case .warning: "exclamationmark.triangle.fill"
        }
    }

    static func color(_ severity: PathIssue.Severity) -> Color {
        switch severity {
        case .error: .red
        case .warning: .orange
        }
    }
}

/// Lays chips out left to right, wrapping onto new lines.
private struct ChipFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for (index, x) in row.items {
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row {
        var items: [(Int, CGFloat)] = []
        var y: CGFloat
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row(y: 0)]
        for (index, view) in subviews.enumerated() {
            let size = view.sizeThatFits(.unspecified)
            if !rows[rows.count - 1].items.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + spacing))
            }
            var row = rows[rows.count - 1]
            let x = row.items.isEmpty ? 0 : row.width + spacing
            row.items.append((index, x))
            row.width = x + size.width
            row.height = max(row.height, size.height)
            rows[rows.count - 1] = row
        }
        return rows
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
            if !card.chips.isEmpty {
                ChipFlow(spacing: 4) {
                    ForEach(card.chips, id: \.self) { chip in
                        Text(chip)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.14)))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 2)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Supports: \(card.chips.joined(separator: ", "))")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
