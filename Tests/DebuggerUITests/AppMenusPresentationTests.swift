import XCTest
import DebuggerCore
@testable import DebuggerUI

final class AppMenusPresentationTests: XCTestCase {
    private func model(_ status: SessionStatus, columns: Set<DisassemblyColumn> = DisassemblyColumn.defaultVisible) -> AppMenusModel {
        .make(status: status, canGoBack: true, canGoForward: false,
              perspectives: PerspectiveRegistry.standard.choices, perspectiveID: "hybrid", visibleColumns: columns)
    }

    func testExecutionRulesMatchToolbarForEveryStatus() {
        let statuses: [SessionStatus] = [
            .disconnected, .connecting, .running, .error("boom"),
            .paused(StopInfo(reason: .breakpointHit)), .paused(StopInfo(reason: .exited)),
        ]
        for status in statuses {
            let toolbar = ToolbarModel.make(
                status: status, sessionTitle: nil,
                activity: ActivityModel(txActive: false, rxActive: false, isLoading: false, loadingLabel: nil, showLoadedFlash: false),
                canGoBack: true, canGoForward: false, architecture: .x86_64, capabilities: [],
                perspectives: [], perspectiveID: "hybrid"
            )
            XCTAssertEqual(model(status).execution, toolbar.execution, "\(status)")
        }
    }

    func testContinueBecomesRestartAfterExit() {
        XCTAssertEqual(model(.paused(StopInfo(reason: .breakpointHit))).continueTitle, "Continue")
        XCTAssertEqual(model(.paused(StopInfo(reason: .exited))).continueTitle, "Restart")
    }

    func testLastVisibleColumnCannotBeHidden() {
        let items = model(.disconnected, columns: [.mnemonic]).columns
        XCTAssertEqual(items.count, DisassemblyColumn.allCases.count)
        XCTAssertEqual(items.first { $0.column == .mnemonic }?.isEnabled, false)
        XCTAssertTrue(items.filter { $0.column != .mnemonic }.allSatisfy { !$0.isVisible && $0.isEnabled })
    }

    func testNavigationAndPerspectiveTitles() {
        let m = model(.disconnected)
        XCTAssertTrue(m.canGoBack)
        XCTAssertFalse(m.canGoForward)
        XCTAssertEqual(m.perspectives.map(\.menuTitle), [
            "Source-First Perspective", "Hybrid Source + Disassembly", "Low-Level 4-Pane Perspective",
        ])
        XCTAssertEqual(m.perspectives.map(\.shortcut), [1, 2, 3])   // ⌘1–3 shortcuts
    }

    func testSourceTabCommandsNeedTheSourcePaneOnScreen() {
        func menus(_ tabs: [String], active: String?, visible: Bool = true) -> AppMenusModel {
            .make(status: .disconnected, canGoBack: false, canGoForward: false, perspectives: [], perspectiveID: "",
                  visibleColumns: [], sourceTabs: tabs, activeSourceFile: active, isSourceVisible: visible)
        }
        let two = menus(["/a.c", "/b.c"], active: "/a.c")
        XCTAssertTrue(two.canCloseSourceTab)
        XCTAssertTrue(two.canSwitchSourceTabs)

        let hidden = menus(["/a.c", "/b.c"], active: "/a.c", visible: false)
        XCTAssertFalse(hidden.canCloseSourceTab)
        XCTAssertFalse(hidden.canSwitchSourceTabs)

        let one = menus(["/a.c"], active: "/a.c")
        XCTAssertTrue(one.canCloseSourceTab)
        XCTAssertFalse(one.canSwitchSourceTabs)

        // Showing a file that couldn't be loaded: nothing to close, but the tabs can be reached.
        let missing = menus(["/a.c"], active: "/gone.c")
        XCTAssertFalse(missing.canCloseSourceTab)
        XCTAssertTrue(missing.canSwitchSourceTabs)

        XCTAssertFalse(AppMenusModel.noSession.canCloseSourceTab)
        XCTAssertFalse(AppMenusModel.noSession.canSwitchSourceTabs)
    }
}
