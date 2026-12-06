import SwiftUI
import AppKit
import DebuggerCore

/// Pure view: renders a `SymbolsPanelModel` and reports `SymbolsPanelAction`s.
public struct SymbolsPanel: View {
    let model: SymbolsPanelModel
    let onAction: (SymbolsPanelAction) -> Void

    public init(model: SymbolsPanelModel, onAction: @escaping (SymbolsPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    @State private var query = ""
    @State private var kind: SymbolKindFilter = .all
    @State private var selection = Set<SymbolRowModel.ID>()
    @State private var sortOrder = [KeyPathComparator(\SymbolRowModel.addressValue)]

    public var body: some View {
        let search = SymbolSearchResult.search(query, kind: kind, in: model.rows)
        VStack(spacing: 0) {
            SymbolsSearchBar(
                query: $query, kind: $kind, result: search, model: model,
                onReload: { onAction(.reload) }
            )
            Divider()
            if let message = model.emptyMessage {
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                table(search.rows.sorted(using: sortOrder))
            }
        }
    }

    private func table(_ rows: [SymbolRowModel]) -> some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("") { row in
                KindBadge(row: row)
            }
            .width(22)
            TableColumn("Name", value: \.name) { row in
                Text(row.name)
                    .font(.system(size: 12, design: .monospaced))
                    .fontWeight(row.isGlobal ? .medium : .regular)
                    .help(row.isGlobal ? "Global symbol" : "Local (file-static) symbol")
            }
            .width(min: 160, ideal: 260)
            TableColumn("Address", value: \.addressValue) { row in
                Text(row.addressText)
                    .font(.system(size: 12, design: .monospaced))
            }
            .width(min: 120, ideal: 160)
            TableColumn("Size", value: \.sizeValue) { row in
                Text(row.sizeText)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .width(min: 50, ideal: 70)
            TableColumn("Location") { row in
                Text(row.locationText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .help(row.file ?? row.locationText)
            }
            .width(min: 100, ideal: 180)
        }
        .contextMenu(forSelectionType: SymbolRowModel.ID.self) { ids in
            if let row = rows.first(where: { ids.contains($0.id) }) {
                menu(for: row)
            }
        } primaryAction: { ids in
            guard let row = rows.first(where: { ids.contains($0.id) }) else { return }
            onAction(row.primaryAction)
        }
    }

    @ViewBuilder
    private func menu(for row: SymbolRowModel) -> some View {
        Button("Disassemble") { onAction(row.disassembleAction) }
        Button("Show in Hex Dump") { onAction(row.showHexAction) }
        if let open = row.openSourceAction {
            Button("Open Source") { onAction(open) }
        }
        if row.kind == .function {
            Divider()
            Button("Toggle Breakpoint") { onAction(.toggleBreakpoint(row.address)) }
        }
        Divider()
        Button("Copy Name") { copy(row.name) }
        Button("Copy Address") { copy(row.addressText) }
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

/// Name / address field, kind filter, count and reload.
private struct SymbolsSearchBar: View {
    @Binding var query: String
    @Binding var kind: SymbolKindFilter
    let result: SymbolSearchResult
    let model: SymbolsPanelModel
    let onReload: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Filter by name, or 0x… to look up an address", text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 12, design: .monospaced))
            if let status = result.statusText {
                Text(status)
                    .font(.system(size: 11, design: .monospaced))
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
            Picker("Kind", selection: $kind) {
                ForEach(SymbolKindFilter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if let error = model.errorText {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(error)
            }
            Text(model.countText)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize()
            if model.isLoading {
                ProgressView().controlSize(.small)
            } else {
                Button(action: onReload) {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Reload the symbol table")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

private struct KindBadge: View {
    let row: SymbolRowModel

    var body: some View {
        Text(row.kindBadge)
            .font(.system(size: 10, weight: .bold, design: .monospaced))
            .frame(width: 16, height: 16)
            .background(row.kind == .function ? Color.blue.opacity(0.22) : Color.green.opacity(0.22))
            .clipShape(RoundedRectangle(cornerRadius: 3))
            .help(row.kind == .function ? "Function" : "Variable")
    }
}

#if DEBUG
struct SymbolsPanel_Previews: PreviewProvider {
    static var previews: some View {
        SymbolsPanel(
            model: .make(symbols: [
                SymbolInfo(name: "_start", kind: .function, address: Address(0xffff_8000_0010_0000), size: 0x80,
                           section: ".text", module: "kernel.elf"),
                SymbolInfo(name: "mmu_map_range", kind: .function, address: Address(0xffff_8000_0010_2400), size: 0x48,
                           section: ".text", module: "kernel.elf", file: "kernel/arch/aarch64/mmu.c", line: 10),
                SymbolInfo(name: "boot_stack", kind: .variable, address: Address(0xffff_8000_001f_0000), size: 0x10000,
                           isGlobal: false, section: ".bss", module: "kernel.elf"),
            ], isStale: false, isLoading: false, loadError: nil),
            onAction: { print($0) }
        )
        .frame(width: 760, height: 220)
    }
}
#endif
