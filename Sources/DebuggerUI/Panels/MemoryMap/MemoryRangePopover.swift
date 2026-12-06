import SwiftUI
import DebuggerCore

/// Picks the part of a memory-map region to load into the hex dump or the disassembly pane.
struct MemoryRangePopover: View {
    @Binding var draft: MemoryRangeDraft
    let onConfirm: (MemoryMapPanelAction) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(draft.kind.title)
                    .font(.headline)
                Text("\(draft.regionName)  \(draft.regionStart.shortHex) – \(draft.regionEnd.shortHex)  (\(MemoryRangeDraft.sizeText(draft.regionLength)))")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Start")
                        .gridColumnAlignment(.trailing)
                    addressField("Start address", text: $draft.startText)
                }
                GridRow {
                    Text("End")
                    addressField("End address (exclusive)", text: $draft.endText)
                }
            }
            .font(.system(size: 12))

            RangeBar(fractions: draft.fractions)
                .frame(height: 6)

            HStack(spacing: 6) {
                ForEach(draft.kind.presetLengths, id: \.self) { length in
                    Button(MemoryRangeDraft.sizeText(length)) { draft.applyLength(length) }
                        .disabled(length > draft.regionLength)
                }
                Button(draft.wholeRegionFits ? "Whole Region" : "Max") { draft.selectWholeRegion() }
                    .help(draft.wholeRegionFits
                          ? "Select all of \(draft.regionName)"
                          : "Select the largest range allowed from the region start")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            HStack(alignment: .firstTextBaseline) {
                if let message = draft.validationMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                } else {
                    Text(draft.lengthText)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
                Button("Cancel", action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(draft.kind.confirmTitle) {
                    if let action = draft.action { onConfirm(action) }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isValid)
            }
            .font(.system(size: 11.5))
        }
        .padding(12)
        .frame(width: 400)
    }

    private func addressField(_ prompt: String, text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .textFieldStyle(.roundedBorder)
            .font(.system(size: 12, design: .monospaced))
            .onSubmit { if let action = draft.action { onConfirm(action) } }
    }
}

/// The selected range drawn over the whole region.
private struct RangeBar: View {
    let fractions: (lead: Double, span: Double)?

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.secondary.opacity(0.2))
                if let fractions {
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(3, geo.size.width * fractions.span))
                        .offset(x: min(geo.size.width - 3, geo.size.width * fractions.lead))
                }
            }
        }
    }
}
