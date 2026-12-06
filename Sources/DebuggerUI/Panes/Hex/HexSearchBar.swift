import SwiftUI
import DebuggerCore

/// Find text or byte sequences in the loaded memory; Return / ⌘G step to the next match.
struct HexSearchBar: View {
    let model: HexPaneModel
    let onAction: (HexPaneAction) -> Void

    private var query: HexSearchQuery { model.searchQuery }

    private func update(_ change: (inout HexSearchQuery) -> Void) {
        var next = query
        change(&next)
        onAction(.search(next))
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)

            TextField(query.mode == .text ? "Find text in loaded memory" : "Find bytes (e.g. 7f 45 4c 46)",
                      text: Binding(get: { query.text }, set: { text in update { $0.text = text } }))
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
                .onSubmit { onAction(.nextMatch) }

            if let status = model.searchStatusText {
                Text(status)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(model.searchFailed ? Color.orange : Color.secondary)
                    .lineLimit(1)
            }

            if !query.isEmpty {
                Button {
                    update { $0.text = "" }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Clear search")
            }

            HStack(spacing: 2) {
                Button { onAction(.previousMatch) } label: { Image(systemName: "chevron.up") }
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                    .help("Previous match (⇧⌘G)")
                Button { onAction(.nextMatch) } label: { Image(systemName: "chevron.down") }
                    .keyboardShortcut("g", modifiers: .command)
                    .help("Next match (⌘G)")
            }
            .buttonStyle(.borderless)
            .disabled(!model.canStepMatches)

            Toggle(isOn: Binding(get: { query.caseSensitive }, set: { value in update { $0.caseSensitive = value } })) {
                Text("Aa")
                    .font(.system(size: 11, weight: .semibold))
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .disabled(query.mode != .text)
            .help("Match case (text only)")

            Picker("", selection: Binding(get: { query.mode }, set: { mode in update { $0.mode = mode } })) {
                ForEach(HexSearchMode.allCases) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 100)
            .help("Search for text or hex byte values")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}
