import SwiftUI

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

/// Shown while paused in code the debug info has no source for: says why, and offers the two
/// ways forward (load symbols, or work at the instruction level).
struct SourceNoDebugInfoState: View {
    let canLoadSymbols: Bool
    let onAction: (SourcePaneAction) -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 30))
                .foregroundStyle(.secondary)
            Text("No Source for This Location")
                .font(.headline)
            Text("The program has no debug info here (it wasn't built with -g, or this is library code). Step and inspect it in the disassembly.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: 10) {
                Button("Switch to Low-Level") { onAction(.showLowLevel) }
                    .buttonStyle(.borderedProminent)
                if canLoadSymbols {
                    Button("Load Debug Symbols…", action: pickSymbols)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.13, alpha: 1.0)))
    }

    private func pickSymbols() {
        let panel = NSOpenPanel()
        panel.title = "Select dSYM Bundle"
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            onAction(.loadDebugSymbols(path: url.path))
        }
    }
}
