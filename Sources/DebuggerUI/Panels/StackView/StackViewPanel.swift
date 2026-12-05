import SwiftUI
import DebuggerCore

/// Pure view: renders a `StackViewPanelModel` and reports `StackViewPanelAction`s.
public struct StackViewPanel: View {
    let model: StackViewPanelModel
    let onAction: (StackViewPanelAction) -> Void

    public init(model: StackViewPanelModel, onAction: @escaping (StackViewPanelAction) -> Void) {
        self.model = model
        self.onAction = onAction
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(model.title)
                    .font(.caption.bold())
                if let sp = model.stackPointerText {
                    Text(sp)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            Divider()

            ScrollView {
                LazyVStack(spacing: 2) {
                    if let slots = model.slots {
                        ForEach(slots) { slot in
                            StackSlotRow(slot: slot) { addr in onAction(.followInHex(addr)) }
                        }
                    } else {
                        Text("Stack memory unavailable")
                            .foregroundStyle(.secondary)
                            .padding(12)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

private struct StackSlotRow: View {
    let slot: StackSlotModel
    let onFollow: (Address) -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(slot.offsetLabel)
                .font(.system(size: 11, weight: slot.isStackPointer ? .bold : .regular, design: .monospaced))
                .foregroundStyle(slot.isStackPointer ? Color.yellow : Color.secondary)
                .frame(width: 34, alignment: .trailing)

            Text(slot.addressText)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)

            Text(slot.valueText)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)

            Spacer()

            if let addr = slot.followAddress {
                Button("Hex") { onFollow(addr) }
                    .buttonStyle(.borderless)
                    .font(.caption2)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 2)
        .background(slot.isStackPointer ? Color.yellow.opacity(0.10) : Color.clear)
    }
}

#if DEBUG
struct StackViewPanel_Previews: PreviewProvider {
    static var previews: some View {
        var bytes = Data()
        for word: UInt64 in [0xffff_8000_1234_5678, 0x2a, 0xffff_8000_0000_1000, 0] {
            var le = word.littleEndian
            bytes.append(Data(bytes: &le, count: 8))
        }
        return StackViewPanel(
            model: .make(
                chunk: MemoryChunk(address: Address(0xffff_8000_0fff_ff00), bytes: bytes),
                stackPointer: Address(0xffff_8000_0fff_ff00),
                architecture: .x86_64
            ),
            onAction: { print($0) }
        )
        .frame(width: 420, height: 220)
    }
}
#endif
