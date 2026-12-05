import SwiftUI
import AppKit

/// Segmented-style tab strip for the bottom drawer.
public struct BottomDrawerTabBar: View {
    public let tabs: [BottomDrawerTab]
    public let active: BottomDrawerTab
    public let onSelect: (BottomDrawerTab) -> Void

    public init(tabs: [BottomDrawerTab] = BottomDrawerTab.allCases, active: BottomDrawerTab, onSelect: @escaping (BottomDrawerTab) -> Void) {
        self.tabs = tabs
        self.active = active
        self.onSelect = onSelect
    }

    public var body: some View {
        HStack(spacing: 4) {
            ForEach(tabs) { tab in
                let isActive = tab == active
                Button {
                    onSelect(tab)
                } label: {
                    Text(tab.rawValue)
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
