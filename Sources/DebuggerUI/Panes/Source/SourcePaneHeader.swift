import SwiftUI
import AppKit

/// Files button (+ browser popover), current file title, and PC line.
struct SourcePaneHeader: View {
    let model: SourcePaneHeaderModel
    let availableFiles: [String]
    let openPaths: Set<String>
    let onAction: (SourcePaneAction) -> Void

    @State private var isBrowserPresented = false
    @State private var browserQuery = ""

    var body: some View {
        HStack(spacing: 8) {
            Button {
                isBrowserPresented.toggle()
                if isBrowserPresented { onAction(.refreshFiles) }
            } label: {
                Label("Files", systemImage: "folder")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("List and open project / debuggee source files")
            .popover(isPresented: $isBrowserPresented, arrowEdge: .bottom) {
                SourceFilesBrowser(
                    files: availableFiles,
                    openPaths: openPaths,
                    onAction: onAction,
                    onDismiss: { isBrowserPresented = false },
                    query: $browserQuery
                )
            }

            Image(systemName: "doc.text")
                .foregroundStyle(.secondary)
            Text(model.title)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            if let pcLineText = model.pcLineText {
                Text(pcLineText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
