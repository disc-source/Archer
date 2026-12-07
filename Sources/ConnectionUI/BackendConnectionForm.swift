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
        VStack(alignment: .leading, spacing: 24) {
            FormSection(title: "Debugger") {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(model.backends) { card in
                        Button {
                            config = ConnectionConfigEditor.selectingBackend(card.id, in: config)
                        } label: {
                            BackendCard(card: card)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(card.isSelected ? .isSelected : [])
                    }
                }
                // Cards share the tallest card's height.
                .fixedSize(horizontal: false, vertical: true)
            }

            FormSection(title: "Connection") {
                SettingsGroup {
                    if model.rows.isEmpty {
                        Text("This backend needs no configuration.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    }
                    ForEach(Array(model.rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 { Divider() }
                        settingsRow(row)
                    }
                }
                .onChange(of: config) { onAction(.clearTestResult) }
            }

            // What the picked file gives a session, before connecting; then target details fetched
            // by a refresh button, and the Test Connection report.
            if model.insight != nil || model.details.result != nil || model.testResult != nil {
                FormSection(title: "Target") {
                    VStack(alignment: .leading, spacing: 10) {
                        if let insight = model.insight {
                            TargetInsightCard(insight: insight, config: $config, onAction: onAction)
                        }
                        if let details = model.details.result {
                            ConnectionTestResultCard(result: details)
                        }
                        if let result = model.testResult {
                            ConnectionTestResultCard(result: result)
                        }
                    }
                }
            }
        }
        .task(id: model.backendID) {
            detectPaths()
        }
    }

    /// One labelled line of settings: the first field's label on the left, its control (and any
    /// fields sharing the row, each with its own short label) on the right.
    private func settingsRow(_ row: ConnectionFieldRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SettingsLabel(label: ConnectionFieldLabel(row.fields.first?.label ?? ""))
                .frame(width: settingsLabelWidth, alignment: .leading)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ForEach(Array(row.fields.enumerated()), id: \.element.id) { index, field in
                    if index > 0 {
                        Text(ConnectionFieldLabel(field.label).title)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    control(for: field, inRow: row.fields.count > 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 7)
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
            TextField(field.label, text: stringBinding(field), prompt: Text(""))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
        case .number:
            TextField(field.label, value: intBinding(field), format: .number.grouping(.never))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12, design: .monospaced))
                .frame(width: inRow ? 80 : 120)
        case .toggle:
            Toggle(field.label, isOn: boolBinding(field))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        case .choice(let choices, let segmented):
            let picker = Picker(field.label, selection: stringBinding(field)) {
                ForEach(choices) { choice in
                    Text(choice.title).tag(choice.value)
                }
            }
            .labelsHidden()
            .fixedSize()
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
        VStack(alignment: .leading, spacing: 3) {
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
            TextField(title, text: $path, prompt: Text(""))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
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
                .fixedSize()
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
    @State private var isHovered = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: card.iconName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(card.isSelected ? Color.white : Color.secondary)
                    .frame(width: 30, height: 30)
                    .background(
                        RoundedRectangle(cornerRadius: 7)
                            .fill(card.isSelected ? Color.accentColor : Color.secondary.opacity(0.12))
                    )
                    .accessibilityHidden(true)
                Text(card.displayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: card.isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(card.isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
                    .accessibilityHidden(true)
            }
            Text(card.subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !card.chips.isEmpty {
                ChipFlow(spacing: 4) {
                    ForEach(card.chips, id: \.self) { chip in
                        Text(chip)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.secondary.opacity(0.12)))
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Supports: \(card.chips.joined(separator: ", "))")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(card.isSelected ? Color.accentColor.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(card.isSelected ? Color.accentColor
                              : Color.secondary.opacity(isHovered ? 0.45 : 0.2),
                              lineWidth: card.isSelected ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10))
        .onHover { isHovered = $0 }
    }
}

/// A setting's name, with its parenthetical (e.g. "optional") as a smaller hint beneath.
private struct SettingsLabel: View {
    let label: ConnectionFieldLabel

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label.title)
                .font(.system(size: 12.5))
            if let hint = label.hint {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A titled block of the form.
private struct FormSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
            content
        }
    }
}

/// Rows of settings in one rounded box, like a grouped form but aligned with the page.
private struct SettingsGroup<Content: View>: View {

    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.secondary.opacity(0.2)))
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(tint.opacity(0.3)))
    }
}

/// Width of the label column in the settings rows.
private let settingsLabelWidth: CGFloat = 170
