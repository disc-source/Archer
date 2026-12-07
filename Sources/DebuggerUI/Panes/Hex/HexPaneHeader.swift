import SwiftUI

/// Address / expression field, memory space picker, Write (patch) button, and base address.
struct HexPaneHeader: View {
    let model: HexPaneModel
    let onAction: (HexPaneAction) -> Void

    @State private var addressInput = ""
    @State private var isPatchPresented = false
    @State private var patchDraft = MemoryPatchDraft()

    var body: some View {
        HStack(spacing: 8) {
            TextField("Address or expr (e.g. 0xffff800000208000 or x0)", text: $addressInput)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .frame(maxWidth: 280)
                .onSubmit { onAction(.navigate(input: addressInput)) }

            if let picker = model.memorySpacePicker {
                Picker("", selection: Binding(
                    get: { picker.selectedID },
                    set: { id in picker.action(for: id).map(onAction) }
                )) {
                    ForEach(picker.options) { option in
                        Text(option.title).tag(option.id)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 140)
            }

            if model.showsPatchButton {
                Button {
                    patchDraft.address = model.defaultPatchAddress
                    isPatchPresented.toggle()
                } label: {
                    Label("Write", systemImage: "pencil")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!model.canPatch)
                .help("Patch target memory bytes")
                .popover(isPresented: $isPatchPresented, arrowEdge: .bottom) {
                    MemoryPatchPopover(
                        draft: $patchDraft,
                        onWrite: {
                            onAction(.writeMemory(patchDraft))
                            patchDraft.bytes = ""
                            isPatchPresented = false
                        },
                        onCancel: { isPatchPresented = false }
                    )
                }
            }

            Spacer()
            Text(model.byteCountText.isEmpty ? model.baseAddressText : "\(model.baseAddressText) · \(model.byteCountText)")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
    }
}
