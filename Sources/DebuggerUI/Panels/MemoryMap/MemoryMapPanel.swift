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

    public var body: some View {
        List(model.rows) { row in
            MemoryRegionRow(row: row, onAction: onAction)
        }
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

            Button("Hex") { onAction(.followInHex(row.start)) }
                .buttonStyle(.borderless)
            if let section = row.section {
                Button("Disasm") { onAction(.disassembleSection(section)) }
                    .buttonStyle(.borderless)
                    .help("Disassemble all of \(row.name) (\(section.rangeText))")
            }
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
