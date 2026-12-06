import SwiftUI
import AppKit

/// Facts shown in the About panel. A packaged app reads its version from Info.plist
/// (`scripts/package_app.sh`); `swift run` has no Info.plist, so it falls back to `fallbackVersion`.
enum AppInfo {
    static let name = "Archer"
    static let fallbackVersion = "0.1.0"
    static let summary = "A native macOS debugger for QEMU, OS kernels and local programs, over GDB/MI3 and LLDB."
    static let repositoryURL = URL(string: "https://github.com/sahayaraj-v/gdb-ui")!

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? fallbackVersion
    }

    static var build: String? {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
    }
}

/// Replaces the app menu's About item with one that opens the standard About panel filled in
/// with Archer's name, icon, version and credits.
struct AboutCommands: Commands {
    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About \(AppInfo.name)") { showAboutPanel() }
        }
    }

    @MainActor
    private func showAboutPanel() {
        var options: [NSApplication.AboutPanelOptionKey: Any] = [
            .applicationName: AppInfo.name,
            .applicationVersion: AppInfo.version,
            .credits: credits(),
        ]
        // The panel shows "Version X (build)"; an empty build drops the parentheses.
        options[.version] = AppInfo.build.flatMap { $0 == AppInfo.version ? nil : $0 } ?? ""
        if let icon = NSApplication.shared.applicationIconImage {
            options[.applicationIcon] = icon
        }
        NSApplication.shared.orderFrontStandardAboutPanel(options: options)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func credits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let body: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let credits = NSMutableAttributedString(string: AppInfo.summary + "\n\n", attributes: body)
        var link = body
        link[.link] = AppInfo.repositoryURL
        credits.append(NSAttributedString(string: AppInfo.repositoryURL.absoluteString, attributes: link))
        return credits
    }
}
