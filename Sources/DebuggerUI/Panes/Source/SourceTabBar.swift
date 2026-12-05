import SwiftUI
import AppKit

/// Horizontally scrolling bar of open source files.
struct SourceTabBar: View {
    let tabs: [SourceTabModel]
    let onAction: (SourcePaneAction) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(tabs) { tab in
                    SourceTabChip(tab: tab, onAction: onAction)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .background(Color(nsColor: NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.15, alpha: 1.0)))
    }
}

private struct SourceTabChip: View {
    let tab: SourceTabModel
    let onAction: (SourcePaneAction) -> Void

    var body: some View {
        HStack(spacing: 5) {
            switch tab.marker {
            case .pc: markerDot(.yellow)
            case .breakpoint: markerDot(.red)
            case .none: EmptyView()
            }
            Text(tab.displayName)
                .font(.system(size: 11.5, weight: tab.isActive ? .semibold : .regular, design: .monospaced))
                .foregroundStyle(tab.isActive ? Color.primary : Color.secondary)
                .lineLimit(1)
            Button {
                onAction(.closeTab(path: tab.path))
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close \(tab.displayName)")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(tab.isActive ? Color.accentColor.opacity(0.22) : Color(nsColor: .controlBackgroundColor).opacity(0.5))
        .overlay(
            RoundedRectangle(cornerRadius: 5)
                .stroke(tab.isActive ? Color.accentColor.opacity(0.6) : Color.secondary.opacity(0.18), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .contentShape(Rectangle())
        .onTapGesture { onAction(.selectTab(path: tab.path)) }
        .help(tab.path)
    }

    private func markerDot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }
}
