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
                            onAction(.clearTestResult)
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
                    if model.showsFixturePicker {
                        Picker("Mock Kernel Fixture", selection: Binding(
                            get: { config.fixtureID },
                            set: {
                                config = ConnectionConfigEditor.selectingFixture($0, in: config)
                                onAction(.clearTestResult)
                            }
                        )) {
                            ForEach(model.fixtureOptions) { option in
                                Text(option.title).tag(option.id)
                            }
                        }
                    } else {
                        Text("No configuration options available for backend '\(model.backendID)'.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }

            // 3. Test Connection Diagnostic Card
            if let result = model.testResult {
                ConnectionTestResultCard(result: result)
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
