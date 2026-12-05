import SwiftUI
import AppKit

/// Placeholder shown instead of the canvas: missing local file, or nothing open yet.
struct SourceEmptyState: View {
    /// Path from debug info that could not be found locally; nil means no file is open.
    let missingPath: String?
    let onAction: (SourcePaneAction) -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.questionmark")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            if let missingPath {
                Text("Source file not found locally")
                    .font(.headline)
                Text(missingPath)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Button("Locate Source Folder…", action: locateFolder)
                    .buttonStyle(.borderedProminent)
            } else {
                Text("No Source File Open")
                    .font(.headline)
                Text("Click Files above to open any source file, or step into code with debug symbols (-g).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)))
    }

    private func locateFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Project / Kernel Source Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            onAction(.addSearchRoot(path: url.path))
        }
    }
}
