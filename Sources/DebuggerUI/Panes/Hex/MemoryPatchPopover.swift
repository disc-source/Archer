import SwiftUI
import DebuggerCore

/// "Patch Memory Bytes" form.
struct MemoryPatchPopover: View {
    @Binding var draft: MemoryPatchDraft
    let onWrite: (_ address: Address, _ bytes: Data) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Patch Memory Bytes")
                .font(.headline)
            TextField("Address (e.g. 0x100004000)", text: $draft.address)
                .font(.system(size: 12, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
            TextField("Hex bytes (e.g. 90 90 90 90)", text: $draft.bytes)
                .font(.system(size: 12, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .frame(width: 240)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Write") {
                    if let address = draft.parsedAddress, let bytes = draft.parsedBytes {
                        onWrite(address, bytes)
                    }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.isValid)
            }
        }
        .padding(12)
    }
}
