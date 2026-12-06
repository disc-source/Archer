import SwiftUI
import DebuggerCore

/// Pure view: renders a `MemoryMapPanelModel` and reports `MemoryMapPanelAction`s.
public struct MemoryMapPanel: View {
    let model: MemoryMapPanelModel
    let onAction: (MemoryMapPanelAction) -> Void

    public init(model: MemoryMapPanelModel, onAction: @escaping (MemoryMapPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    @State private var query = ""

    public var body: some View {
        let search = MemoryMapSearchResult.search(query, in: model.rows)
        VStack(spacing: 0) {
            MemoryMapSearchBar(query: $query, result: search)
            Divider()
            ScrollViewReader { proxy in
                List(model.rows) { row in
                    let isMatch = search.matchedRowIDs.contains(row.id)
                    MemoryRegionRow(row: row, onAction: onAction)
                        .id(row.id)
                        .listRowBackground(isMatch ? Color.accentColor.opacity(0.28) : nil)
                }
                .onChange(of: search.firstMatchID) { _, id in
                    guard let id else { return }
                    withAnimation { proxy.scrollTo(id, anchor: .center) }
                }
            }
        }
    }
}

/// Address field: highlights the regions containing the typed address.
private struct MemoryMapSearchBar: View {
    @Binding var query: String
    let result: MemoryMapSearchResult

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Find region containing address (e.g. 0xffff800000100000)", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
            if let status = result.statusText {
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(result.isFailure ? Color.orange : Color.secondary)
                    .lineLimit(1)
            }
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

private struct MemoryRegionRow: View {
    let row: MemoryRegionRowModel
    let onAction: (MemoryMapPanelAction) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(row.permissionsBadge)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(row.isExecutable ? Color.blue.opacity(0.22) : Color.green.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 4))

            Text(row.rangeText)
                .font(.system(size: 12, design: .monospaced))

            Text(row.name)
                .font(.system(size: 12, weight: .medium))

            if let phys = row.physicalText {
                Text(phys)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Hex") { present(.hex) }
                .buttonStyle(.borderless)
                .help("Choose a range of \(row.name) to show in the hex dump")
                .popover(isPresented: isPresented(.hex), arrowEdge: .bottom) { popover(.hex) }
            if row.section != nil {
                Button("Disasm") { present(.disassembly) }
                    .buttonStyle(.borderless)
                    .help("Choose a range of \(row.name) to disassemble")
                    .popover(isPresented: isPresented(.disassembly), arrowEdge: .bottom) { popover(.disassembly) }
            }
        }
    }

    /// Which popover is open. Kept apart from `draft` so the content never goes empty while closing.
    @State private var presented: MemoryRangeKind?
    @State private var draft: MemoryRangeDraft?
    /// Confirmed range, run once the popover has gone (see `popover(_:)`).
    @State private var pendingAction: MemoryMapPanelAction?

    private func present(_ kind: MemoryRangeKind) {
        pendingAction = nil
        draft = MemoryRangeDraft(kind: kind, row: row)
        presented = kind
    }

    private func isPresented(_ kind: MemoryRangeKind) -> Binding<Bool> {
        Binding(
            get: { presented == kind },
            set: { if !$0 { presented = nil } }
        )
    }

    private func popover(_ kind: MemoryRangeKind) -> some View {
        MemoryRangePopover(
            draft: Binding(
                get: { draft ?? MemoryRangeDraft(kind: kind, row: row) },
                set: { draft = $0 }
            ),
            onConfirm: { action in
                pendingAction = action
                presented = nil
            },
            onCancel: { presented = nil }
        )
        // The action reveals the Hex / Disassembly tab, which can replace this panel (the popover's
        // anchor) in the same tab group. Doing that while the popover is still closing leaves it
        // orphaned on screen, so the action runs only once the popover content is gone.
        .onDisappear {
            guard let action = pendingAction else { return }
            pendingAction = nil
            onAction(action)
        }
    }
}

#if DEBUG
struct MemoryMapPanel_Previews: PreviewProvider {
    static var previews: some View {
        MemoryMapPanel(
            model: .make(regions: [
                MemoryRegion(start: Address(0xffff_8000_0010_0000), end: Address(0xffff_8000_0020_0000),
                             permissions: [.read, .execute], name: ".text", physicalBase: Address(0x4010_0000)),
                MemoryRegion(start: Address(0xffff_8000_0020_0000), end: Address(0xffff_8000_0030_0000),
                             permissions: [.read, .write], name: ".data")
            ]),
            onAction: { print($0) }
        )
        .frame(width: 640, height: 200)
    }
}
#endif
