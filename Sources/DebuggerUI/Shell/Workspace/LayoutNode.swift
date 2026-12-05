import CoreGraphics
import DebuggerCore

/// Split direction: `.horizontal` lays children side by side (`HSplitView`),
/// `.vertical` stacks them top to bottom (`VSplitView`).
public enum SplitAxis: String, Codable, Sendable {
    case horizontal
    case vertical
}

/// Frame limits for a node; `nil` leaves that dimension unconstrained.
public struct SizeHints: Codable, Hashable, Sendable {
    public var minWidth: CGFloat?
    public var idealWidth: CGFloat?
    public var maxWidth: CGFloat?
    public var minHeight: CGFloat?
    public var idealHeight: CGFloat?
    public var maxHeight: CGFloat?

    public init(
        minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil,
        minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil
    ) {
        self.minWidth = minWidth
        self.idealWidth = idealWidth
        self.maxWidth = maxWidth
        self.minHeight = minHeight
        self.idealHeight = idealHeight
        self.maxHeight = maxHeight
    }

    public static let flexible = SizeHints()
    public var isFlexible: Bool { self == .flexible }
}

/// A perspective's arrangement: components, split views and tab groups, nested freely.
public indirect enum LayoutNode: Codable, Hashable, Sendable {
    case component(WorkspaceComponent, size: SizeHints = .flexible)
    case split(SplitAxis, [LayoutNode], size: SizeHints = .flexible)
    /// Tabbed components with a tab bar. `id` keys the selected tab, so groups sharing an id
    /// across perspectives (the bottom drawer) keep the same selection.
    case tabs(id: String, [WorkspaceComponent], size: SizeHints = .flexible)

    /// Where a component sits: on its own, or as a tab of the named group.
    public struct Placement: Hashable, Sendable {
        public let component: WorkspaceComponent
        public let tabGroup: String?
    }

    /// Every component in the layout, in tree order.
    public var placements: [Placement] {
        switch self {
        case .component(let component, _):
            return [Placement(component: component, tabGroup: nil)]
        case .split(_, let children, _):
            return children.flatMap(\.placements)
        case .tabs(let id, let components, _):
            return components.map { Placement(component: $0, tabGroup: id) }
        }
    }

    /// Tab groups in tree order, with their tabs.
    public var tabGroups: [(id: String, tabs: [WorkspaceComponent])] {
        switch self {
        case .component: return []
        case .split(_, let children, _): return children.flatMap(\.tabGroups)
        case .tabs(let id, let components, _): return [(id, components)]
        }
    }

    /// A group's tabs the backend supports.
    public static func availableTabs(_ tabs: [WorkspaceComponent], capabilities: BackendCapabilities) -> [WorkspaceComponent] {
        tabs.filter { $0.isAvailable(with: capabilities) }
    }

    /// The selected tab of a group: the one in `activeTabs` if the group shows it, else the first.
    /// `tabs` are the tabs shown (see `availableTabs`).
    public static func activeTab(of tabs: [WorkspaceComponent], groupID: String,
                                 activeTabs: [String: WorkspaceComponent]) -> WorkspaceComponent? {
        if let chosen = activeTabs[groupID], tabs.contains(chosen) { return chosen }
        return tabs.first
    }

    /// Components on screen: every standalone one plus the selected tab of each group, among
    /// the tabs `capabilities` allow.
    public func visibleComponents(activeTabs: [String: WorkspaceComponent],
                                  capabilities: BackendCapabilities) -> Set<WorkspaceComponent> {
        switch self {
        case .component(let component, _):
            return [component]
        case .split(_, let children, _):
            return children.reduce(into: []) {
                $0.formUnion($1.visibleComponents(activeTabs: activeTabs, capabilities: capabilities))
            }
        case .tabs(let id, let components, _):
            let shown = Self.availableTabs(components, capabilities: capabilities)
            return Self.activeTab(of: shown, groupID: id, activeTabs: activeTabs).map { [$0] } ?? []
        }
    }

    public enum Issue: Hashable, Sendable {
        case duplicateComponent(WorkspaceComponent)
        case duplicateTabGroup(String)
        case emptySplit
        case emptyTabGroup(String)
    }

    /// Problems that make a layout unusable. Each component may appear once: two containers on
    /// the same store state would show the same data and fight over selection.
    public var issues: [Issue] {
        var found: [Issue] = []
        var seen = Set<WorkspaceComponent>()
        for placement in placements where !seen.insert(placement.component).inserted {
            found.append(.duplicateComponent(placement.component))
        }
        var groups = Set<String>()
        for group in tabGroups where !groups.insert(group.id).inserted {
            found.append(.duplicateTabGroup(group.id))
        }
        func checkEmpty(_ node: LayoutNode) {
            switch node {
            case .component: break
            case .split(_, let children, _):
                if children.isEmpty { found.append(.emptySplit) }
                children.forEach(checkEmpty)
            case .tabs(let id, let components, _):
                if components.isEmpty { found.append(.emptyTabGroup(id)) }
            }
        }
        checkEmpty(self)
        return found
    }
}
