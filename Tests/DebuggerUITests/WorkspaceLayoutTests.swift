import XCTest
import DebuggerCore
@testable import DebuggerUI

final class WorkspaceLayoutTests: XCTestCase {
    private let registry = PerspectiveRegistry.standard
    private let drawer = PerspectiveRegistry.bottomDrawerID
    private let drawerTabs: [WorkspaceComponent] = [.hex, .stack, .console, .debugger, .qemuMonitor, .wireLog, .breakpoints, .memoryMap, .symbols]
    /// Every capability a drawer tab needs.
    private let monitor: BackendCapabilities = [.monitorCommands, .symbolTable, .wireTrafficLog]

    private func visible(_ selection: WorkspaceSelection, _ capabilities: BackendCapabilities = [.monitorCommands, .symbolTable, .wireTrafficLog]) -> Set<WorkspaceComponent> {
        registry.visibleComponents(selection, capabilities: capabilities)
    }

    private func needs(_ perspective: String, tab: WorkspaceComponent) -> Set<WorkspaceData> {
        let selection = WorkspaceSelection(perspectiveID: perspective, activeTabs: [drawer: tab])
        return visible(selection).reduce(into: []) { $0.formUnion($1.dataNeeds) }
    }

    /// The data loaded for each built-in perspective and drawer tab matches the rules that were
    /// hard-coded in `DebugStore` before layouts became data.
    func testDataNeedsMatchThePreviousHardCodedRules() {
        for perspective in ["source", "hybrid", "low-level"] {
            for tab in drawerTabs {
                let sourceFirst = perspective == "source"
                let lowLevel = perspective == "low-level"
                var expected = Set<WorkspaceData>()
                if !sourceFirst { expected.insert(.disassembly) }
                if !sourceFirst || tab == .stack { expected.insert(.registers) }
                if lowLevel || tab == .hex { expected.insert(.hex) }
                if lowLevel || tab == .stack { expected.insert(.stack) }
                // The old rule also loaded the memory map behind Low-Level's hidden drawer.
                if tab == .memoryMap && !lowLevel { expected.insert(.memoryMap) }
                if tab == .symbols && !lowLevel { expected.insert(.symbols) }
                XCTAssertEqual(needs(perspective, tab: tab), expected, "\(perspective) / \(tab)")
            }
        }
    }

    func testBuiltInPerspectives() {
        XCTAssertEqual(registry.all.map(\.id), ["source", "hybrid", "low-level"])
        XCTAssertEqual(registry.initialSelection, WorkspaceSelection(perspectiveID: "hybrid"))
        for perspective in registry.all {
            XCTAssertEqual(perspective.layout.issues, [], perspective.id)
        }
        XCTAssertEqual(registry.descriptor(id: "low-level")?.layout.tabGroups.count, 0)
    }

    func testVisibleComponentsShowOnlyTheSelectedTab() {
        XCTAssertEqual(visible(WorkspaceSelection(perspectiveID: "source")),
                       [.source, .localsAndWatches, .callStack, .hex])   // first tab by default
        let console = visible(WorkspaceSelection(perspectiveID: "source", activeTabs: [drawer: .console]))
        XCTAssertTrue(console.contains(.console))
        XCTAssertFalse(console.contains(.hex))
        // A selected tab the group doesn't hold falls back to the first.
        XCTAssertEqual(LayoutNode.activeTab(of: [.hex, .stack], groupID: "g", activeTabs: ["g": .console]), .hex)
    }

    func testTabsNeedingMissingCapabilitiesAreHidden() {
        XCTAssertEqual(LayoutNode.availableTabs(drawerTabs, capabilities: []),
                       [.hex, .stack, .console, .debugger, .breakpoints, .memoryMap])
        XCTAssertEqual(LayoutNode.availableTabs(drawerTabs, capabilities: .symbolTable),
                       [.hex, .stack, .console, .debugger, .breakpoints, .memoryMap, .symbols])
        XCTAssertEqual(LayoutNode.availableTabs(drawerTabs, capabilities: [.monitorCommands, .symbolTable]),
                       [.hex, .stack, .console, .debugger, .qemuMonitor, .breakpoints, .memoryMap, .symbols],
                       "the Wire Log shows only with --log-traffic")
        XCTAssertEqual(LayoutNode.availableTabs(drawerTabs, capabilities: monitor), drawerTabs)
        // A selected tab the backend can't show falls back to the first one, which then loads its data.
        let selection = WorkspaceSelection(perspectiveID: "source", activeTabs: [drawer: .qemuMonitor])
        XCTAssertTrue(visible(selection, monitor).contains(.qemuMonitor))
        XCTAssertEqual(visible(selection, []), [.source, .localsAndWatches, .callStack, .hex])
        // On its own (not in a tab group) a component always shows, with its own empty state.
        XCTAssertEqual(LayoutNode.component(.qemuMonitor).visibleComponents(activeTabs: [:], capabilities: []), [.qemuMonitor])
    }

    func testRevealSelectsTabOrSwitchesPerspective() {
        let hybrid = WorkspaceSelection(perspectiveID: "hybrid", activeTabs: [drawer: .console])

        // In a tab group of the current perspective: select its tab.
        XCTAssertEqual(registry.revealing(.hex, from: hybrid),
                       WorkspaceSelection(perspectiveID: "hybrid", activeTabs: [drawer: .hex]))
        // Already a pane on screen: nothing changes.
        XCTAssertEqual(registry.revealing(.disassembly, from: hybrid), hybrid)
        // Not in the current perspective: the first one that has it (Source → Hybrid, as before).
        let source = WorkspaceSelection(perspectiveID: "source")
        XCTAssertEqual(registry.revealing(.disassembly, from: source).perspectiveID, "hybrid")
        // Low-Level has no QEMU Monitor: switch to Source and select its tab.
        XCTAssertEqual(registry.revealing(.qemuMonitor, from: WorkspaceSelection(perspectiveID: "low-level")),
                       WorkspaceSelection(perspectiveID: "source", activeTabs: [drawer: .qemuMonitor]))
        // Hex is a pane in Low-Level: stay.
        let lowLevel = WorkspaceSelection(perspectiveID: "low-level")
        XCTAssertEqual(registry.revealing(.hex, from: lowLevel), lowLevel)
    }

    func testRevealIsUnchangedWhenNoPerspectiveHasTheComponent() {
        var registry = PerspectiveRegistry(defaultID: "only")
        registry.register(PerspectiveDescriptor(id: "only", title: "Only", layout: .component(.source)))
        let selection = registry.initialSelection
        XCTAssertEqual(registry.revealing(.hex, from: selection), selection)
    }

    func testRegistryOrderReplacementAndFallback() {
        var registry = PerspectiveRegistry.standard
        let console = PerspectiveDescriptor(
            id: "console", title: "Console",
            layout: .split(.horizontal, [.component(.console), .tabs(id: "side", [.breakpoints, .registers])])
        )
        registry.register(console)
        XCTAssertEqual(registry.choices.map(\.shortcut), [1, 2, 3, 4])
        XCTAssertEqual(registry.choices.last?.menuTitle, "Console Perspective")

        registry.register(PerspectiveDescriptor(id: "source", title: "Code", layout: .component(.source)))
        XCTAssertEqual(registry.all.map(\.id), ["source", "hybrid", "low-level", "console"])
        XCTAssertEqual(registry.all[0].title, "Code")

        // Unknown ids fall back to the default perspective.
        XCTAssertEqual(registry.descriptor(id: "gone")?.id, "hybrid")

        for i in 0..<6 {
            registry.register(PerspectiveDescriptor(id: "p\(i)", title: "P\(i)", layout: .component(.console)))
        }
        XCTAssertEqual(registry.choices.count, 10)
        XCTAssertEqual(registry.choices[8].shortcut, 9)
        XCTAssertNil(registry.choices[9].shortcut)
    }

    func testLayoutIssues() {
        let bad = LayoutNode.split(.vertical, [
            .component(.hex),
            .tabs(id: "a", [.hex, .console]),
            .tabs(id: "a", []),
            .split(.horizontal, []),
        ])
        XCTAssertEqual(bad.issues, [.duplicateComponent(.hex), .duplicateTabGroup("a"), .emptyTabGroup("a"), .emptySplit])
    }

    func testLayoutIsCodable() throws {
        let layout = PerspectiveRegistry.hybrid.layout
        let data = try JSONEncoder().encode(layout)
        XCTAssertEqual(try JSONDecoder().decode(LayoutNode.self, from: data), layout)
    }

    func testEveryComponentHasATitle() {
        for component in WorkspaceComponent.allCases {
            XCTAssertFalse(component.title.isEmpty)
        }
        XCTAssertEqual(drawerTabs.map(\.title), ["Hex Dump", "Stack", "Console", "Debugger", "QEMU Monitor", "Wire Log", "Breakpoints", "Memory Map", "Symbols"])
    }
}
