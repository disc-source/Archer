import SwiftUI
import DebuggerCore

/// Symbol-file form: "Load / Relocate Symbols" (add-symbol-file) or "Load Debug Symbols" (dSYM).
struct SymbolsPopover: View {
    let kind: SymbolLoadKind
    @Binding var draft: SymbolLoadDraft
    let onLoad: (_ path: String, _ textOffset: Address?) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(kind.title)
                .font(.headline)
            HStack(spacing: 6) {
                TextField(kind.pathPlaceholder, text: $draft.path)
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 240)
                Button("Browse…", action: browse)
            }
            if kind.showsOffset {
                TextField("Optional .text offset (e.g. 0xffffffff80000000)", text: $draft.offset)
                    .font(.system(size: 12, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                Button("Load") { onLoad(draft.path, kind.showsOffset ? draft.textOffset : nil) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!draft.canLoad)
            }
        }
        .padding(12)
    }

    private func browse() {
        let panel = NSOpenPanel()
        panel.title = kind.browseTitle
        panel.canChooseFiles = true
        panel.canChooseDirectories = kind.allowsBundles
        if panel.runModal() == .OK, let url = panel.url {
            draft.path = url.path
        }
    }
}
