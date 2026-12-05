import SwiftUI

/// Checkbox list for choosing visible disassembly columns.
struct DisassemblyColumnsPopover: View {
    let items: [DisassemblyColumnMenuItem]
    let onAction: (DisassemblyPaneAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Disassembly Columns")
                .font(.system(size: 12, weight: .semibold))

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                ForEach(items, id: \.column) { item in
                    Toggle(
                        item.column.title,
                        isOn: Binding(
                            get: { item.isVisible },
                            set: { onAction(.setColumn(item.column, visible: $0)) }
                        )
                    )
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    .disabled(!item.isEnabled)
                }
            }

            Divider()

            HStack(spacing: 8) {
                Button("Show All") { onAction(.showAllColumns) }
                    .buttonStyle(.link)
                    .font(.caption)

                Spacer()

                Button("Reset") { onAction(.resetColumns) }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .padding(12)
        .frame(width: 195)
    }
}
