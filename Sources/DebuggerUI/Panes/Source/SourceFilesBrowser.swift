import SwiftUI
import AppKit

/// Popover listing known source files with a filter field and an "Open File…" panel.
struct SourceFilesBrowser: View {
    let files: [String]
    let openPaths: Set<String>
    let onAction: (SourcePaneAction) -> Void
    let onDismiss: () -> Void
    /// Filter text; owned by the presenter so it survives closing the popover.
    @Binding var query: String

    var body: some View {
        let rows = SourceFileBrowserRow.filter(files: files, query: query, openPaths: openPaths)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text("Source Files (\(rows.count))")
                    .font(.headline)
                Spacer()
                Button("Open File…", action: openFromPanel)
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                Button {
                    onAction(.refreshFiles)
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Refresh source file list")
            }

            TextField("Filter files…", text: $query)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))

            Divider()

            if rows.isEmpty {
                Text("No source files found. Click Open File… or add a source folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(rows) { row in
                            Button {
                                onAction(.openFile(path: row.path))
                                onDismiss()
                            } label: {
                                SourceFileRowView(row: row)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
        }
        .padding(12)
        .frame(width: 400)
    }

    private func openFromPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Source File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK {
            for url in panel.urls {
                onAction(.openFile(path: url.path))
            }
            onDismiss()
        }
    }
}

private struct SourceFileRowView: View {
    let row: SourceFileBrowserRow

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: row.isOpen ? "doc.text.fill" : "doc.text")
                .font(.system(size: 11))
                .foregroundStyle(row.isOpen ? Color.accentColor : Color.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.fileName)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(.primary)
                Text(row.path)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
