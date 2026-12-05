import SwiftUI
import AppKit
import DebuggerCore

/// "Load / Relocate Symbols" form (add-symbol-file).
struct SymbolsPopover: View {
    @Binding var draft: SymbolLoadDraft
    let onLoad: (_ path: String, _ textOffset: Address?) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Load / Relocate Symbols")
                .font(.headline)
            HStack(spacing: 6) {
                TextField("ELF / Symbol file path…", text: $draft.path)
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                Button("Browse…", action: browse)
            }
            TextField("Optional .text offset (e.g. 0xffffffff80000000)", text: $draft.offset)
                .font(.system(size: 12, design: .monospaced))
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Load") { onLoad(draft.path, draft.textOffset) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!draft.canLoad)
            }
        }
        .padding(12)
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.title = "Select Symbol File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            draft.path = url.path
        }
    }
}
