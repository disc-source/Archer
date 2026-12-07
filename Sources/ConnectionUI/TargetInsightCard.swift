import SwiftUI
import DebuggerCore

/// "What you'll get": what a session will offer for the picked file, why, and how to fix gaps.
/// Informs only; Connect stays enabled whatever it says.
struct TargetInsightCard: View {
    let insight: TargetInsightModel
    @Binding var config: TargetConnectionConfig
    let onAction: (ConnectionAction) -> Void

    private var hasWarning: Bool { insight.notes.contains { $0.severity == .warning } }
    private var tint: Color { hasWarning ? .orange : .accentColor }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: hasWarning ? "exclamationmark.triangle.fill" : "doc.text.magnifyingglass")
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
                Text(insight.summary)
                    .font(.system(size: 13, weight: .semibold))
                    .textSelection(.enabled)
                Spacer()
            }

            if !insight.features.isEmpty {
                featureGrid
            }

            ForEach(Array(insight.notes.enumerated()), id: \.offset) { _, note in
                NoteRow(note: note)
            }

            if let suggestion = insight.suggestion {
                Button {
                    onAction(.switchBackend(suggestion.backendID))
                } label: {
                    Label("Switch to \(suggestion.displayName)", systemImage: "arrow.triangle.swap")
                }
                .buttonStyle(.bordered)
            }

            if let picker = insight.slicePicker {
                slicePicker(picker)
            }

            if let language = insight.language {
                infoRow(icon: "chevron.left.forwardslash.chevron.right",
                        "Written in **\(language.displayName)** (detected from its symbols)")
            }

            if let firstStop = insight.firstStop {
                infoRow(icon: "flag", firstStop)
            }

            if let perspective = insight.perspective {
                perspectiveRow(perspective)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.07))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(tint.opacity(0.3)))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What you'll get")
        .onChange(of: insight.summary) { _, summary in
            AccessibilityNotification.Announcement(summary).post()
        }
    }

    private var featureGrid: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
            ForEach(Array(stride(from: 0, to: insight.features.count, by: 2)), id: \.self) { start in
                GridRow {
                    ForEach(insight.features[start..<min(start + 2, insight.features.count)]) { feature in
                        FeatureRow(feature: feature)
                    }
                }
            }
        }
    }

    private func slicePicker(_ picker: TargetInsightModel.SlicePicker) -> some View {
        Picker("Debug slice", selection: Binding(
            get: { picker.selected },
            set: { config[picker.key] = .string($0.rawValue) }
        )) {
            ForEach(picker.slices, id: \.self) { arch in
                Text(arch.shortName).tag(arch)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private func infoRow(icon: String, _ markdown: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(LocalizedStringKey(markdown))
                .font(.system(size: 12))
                .textSelection(.enabled)
            Spacer()
        }
    }

    private func perspectiveRow(_ perspective: StartPerspectiveModel) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.split.2x2")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Opens in **\(perspective.resolvedTitle)** (\(perspective.reason))")
                .font(.system(size: 12))
            Menu("Change") {
                perspectiveButton("Automatic", id: "", selected: perspective.selectedID)
                Divider()
                ForEach(perspective.options) { option in
                    perspectiveButton(option.title, id: option.id, selected: perspective.selectedID)
                }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
        }
    }

    private func perspectiveButton(_ title: String, id: String, selected: String) -> some View {
        Button {
            config[TargetConnectionConfig.startPerspectiveKey] = id.isEmpty ? nil : .string(id)
        } label: {
            if id == selected {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

private struct FeatureRow: View {
    let feature: TargetFeature

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: feature.isAvailable ? "checkmark" : "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(feature.isAvailable ? .green : .secondary)
                .frame(width: 12)
            Text(feature.title)
                .font(.system(size: 11.5))
                .foregroundStyle(feature.isAvailable ? .primary : .secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(feature.title): \(feature.isAvailable ? "available" : "not available")")
    }
}

private struct NoteRow: View {
    let note: TargetNote

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: note.severity == .warning ? "exclamationmark.triangle.fill" : "info.circle")
                .font(.system(size: 11))
                .foregroundStyle(note.severity == .warning ? .orange : .secondary)
                .frame(width: 14)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(note.message)
                    .font(.system(size: 11.5))
                if let fix = note.fix {
                    Text(fix)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
