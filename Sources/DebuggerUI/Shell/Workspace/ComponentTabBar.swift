import SwiftUI

/// Segmented-style tab strip for a tab group (e.g. the bottom drawer).
public struct ComponentTabBar: View {
    public let tabs: [WorkspaceComponent]
    public let active: WorkspaceComponent
    /// Names the debugger tab ("GDB", "LLDB").
    public let debuggerName: String?
    public let onSelect: (WorkspaceComponent) -> Void

    public init(tabs: [WorkspaceComponent], active: WorkspaceComponent, debuggerName: String? = nil,
                onSelect: @escaping (WorkspaceComponent) -> Void) {
        self.tabs = tabs
        self.active = active
        self.debuggerName = debuggerName
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let isActive = tab == active
                Button {
                    onSelect(tab)
                } label: {
                    Text(tab.title(debuggerName: debuggerName))
                        .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(isActive ? Color.accentColor.opacity(0.22) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
