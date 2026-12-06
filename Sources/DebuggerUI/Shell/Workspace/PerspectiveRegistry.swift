import Foundation
import DebuggerCore

/// A named workspace layout: which components show, and where.
public struct PerspectiveDescriptor: Identifiable, Hashable, Sendable {
    public let id: String
    /// Toolbar picker label.
    public let title: String
    /// View menu item.
    public let menuTitle: String
    /// Command palette description.
    public let subtitle: String
    public let layout: LayoutNode

    public init(id: String, title: String, menuTitle: String? = nil, subtitle: String, layout: LayoutNode) {
        self.id = id
        self.title = title
        self.menuTitle = menuTitle ?? "\(title) Perspective"
        self.subtitle = subtitle
        self.layout = layout
    }
}

/// What the toolbar, menus and palette show for a perspective.
public struct PerspectiveChoice: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let menuTitle: String
    public let subtitle: String
    /// ⌘ digit, from registration order (1–9); `nil` past the ninth.
    public let shortcut: Int?

    public init(id: String, title: String, menuTitle: String, subtitle: String, shortcut: Int?) {
        self.id = id
        self.title = title
        self.menuTitle = menuTitle
        self.subtitle = subtitle
        self.shortcut = shortcut
    }
}

/// Which perspective is showing and the selected tab of each tab group.
public struct WorkspaceSelection: Hashable, Sendable {
    public var perspectiveID: String
    public var activeTabs: [String: WorkspaceComponent]

    public init(perspectiveID: String, activeTabs: [String: WorkspaceComponent] = [:]) {
        self.perspectiveID = perspectiveID
        self.activeTabs = activeTabs
    }
}

/// The perspectives the app offers, in toolbar / menu order. Register more in the app target
/// alongside the backends; registering an existing id replaces that perspective in place.
public struct PerspectiveRegistry: Sendable {
    public private(set) var all: [PerspectiveDescriptor] = []
    /// Shown at launch; falls back to the first perspective if not registered.
    public var defaultID: String

    public init(defaultID: String = "") {
        self.defaultID = defaultID
    }

    public mutating func register(_ perspective: PerspectiveDescriptor) {
        let issues = perspective.layout.issues
        precondition(issues.isEmpty, "Perspective '\(perspective.id)' has an invalid layout: \(issues)")
        if let index = all.firstIndex(where: { $0.id == perspective.id }) {
            all[index] = perspective
        } else {
            all.append(perspective)
        }
    }

    /// The perspective `id` names, else the default, else the first.
    public func descriptor(id: String) -> PerspectiveDescriptor? {
        all.first { $0.id == id } ?? all.first { $0.id == defaultID } ?? all.first
    }

    public var initialSelection: WorkspaceSelection {
        WorkspaceSelection(perspectiveID: descriptor(id: defaultID)?.id ?? "")
    }

    public var choices: [PerspectiveChoice] {
        all.enumerated().map { index, p in
            PerspectiveChoice(id: p.id, title: p.title, menuTitle: p.menuTitle, subtitle: p.subtitle,
                              shortcut: index < 9 ? index + 1 : nil)
        }
    }

    /// Components on screen for `selection` with a backend offering `capabilities`.
    public func visibleComponents(_ selection: WorkspaceSelection, capabilities: BackendCapabilities) -> Set<WorkspaceComponent> {
        descriptor(id: selection.perspectiveID)?.layout
            .visibleComponents(activeTabs: selection.activeTabs, capabilities: capabilities) ?? []
    }

    /// `selection` changed to bring `component` on screen: its tab is selected if the current
    /// perspective holds it; otherwise the first perspective that holds it is shown.
    /// Unchanged if no perspective has it.
    public func revealing(_ component: WorkspaceComponent, from selection: WorkspaceSelection) -> WorkspaceSelection {
        let current = descriptor(id: selection.perspectiveID)
        let target = current.flatMap { holds($0, component) ? $0 : nil } ?? all.first { holds($0, component) }
        guard let target, let placement = target.layout.placements.first(where: { $0.component == component }) else {
            return selection
        }
        var next = selection
        next.perspectiveID = target.id
        if let group = placement.tabGroup { next.activeTabs[group] = component }
        return next
    }

    private func holds(_ perspective: PerspectiveDescriptor, _ component: WorkspaceComponent) -> Bool {
        perspective.layout.placements.contains { $0.component == component }
    }
}

// MARK: - Built-in perspectives

extension PerspectiveRegistry {
    public static let bottomDrawerID = "drawer"

    /// Hex / Stack / Console / QEMU Monitor / Breakpoints / Memory Map / Symbols, shared by the source perspectives.
    public static let bottomDrawer = LayoutNode.tabs(
        id: bottomDrawerID,
        [.hex, .stack, .console, .qemuMonitor, .breakpoints, .memoryMap, .symbols],
        size: SizeHints(minHeight: 180, idealHeight: 230)
    )

    private static let sidebar = SizeHints(minWidth: 280, idealWidth: 340, maxWidth: 460)

    public static let sourceFirst = PerspectiveDescriptor(
        id: "source", title: "Source", menuTitle: "Source-First Perspective",
        subtitle: "Calm source-first layout",
        layout: .split(.vertical, [
            .split(.horizontal, [
                .component(.source, size: SizeHints(minWidth: 520)),
                .split(.vertical, [.component(.localsAndWatches), .component(.callStack)], size: sidebar),
            ]),
            bottomDrawer,
        ])
    )

    public static let hybrid = PerspectiveDescriptor(
        id: "hybrid", title: "Hybrid", menuTitle: "Hybrid Source + Disassembly",
        subtitle: "Synced Source + Disassembly + Registers",
        layout: .split(.vertical, [
            .split(.horizontal, [
                .component(.source, size: SizeHints(minWidth: 340)),
                .component(.disassembly, size: SizeHints(minWidth: 400)),
                .split(.vertical, [.component(.registers), .component(.localsAndWatches)], size: sidebar),
            ]),
            bottomDrawer,
        ])
    )

    public static let lowLevel = PerspectiveDescriptor(
        id: "low-level", title: "Low-Level", menuTitle: "Low-Level 4-Pane Perspective",
        subtitle: "Classic OllyDbg/x64dbg 4-pane layout",
        layout: .split(.vertical, [
            .split(.horizontal, [
                .component(.disassembly, size: SizeHints(minWidth: 520)),
                .component(.registers, size: SizeHints(minWidth: 320, idealWidth: 380)),
            ]),
            .split(.horizontal, [
                .component(.hex, size: SizeHints(minWidth: 480)),
                .split(.vertical, [.component(.stack), .component(.callStack)],
                       size: SizeHints(minWidth: 320, idealWidth: 380)),
            ], size: SizeHints(minHeight: 220, idealHeight: 280)),
        ])
    )

    /// Source, Hybrid and Low-Level (⌘1–3), opening on Hybrid.
    public static var standard: PerspectiveRegistry {
        var registry = PerspectiveRegistry(defaultID: hybrid.id)
        registry.register(sourceFirst)
        registry.register(hybrid)
        registry.register(lowLevel)
        return registry
    }
}
