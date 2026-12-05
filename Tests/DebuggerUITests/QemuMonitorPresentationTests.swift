import XCTest
import DebuggerCore
@testable import DebuggerUI

final class QemuMonitorPresentationTests: XCTestCase {
    private let lines: [ConsoleLine] = [
        ConsoleLine(stream: .debugger, text: "d", prettySpans: [StyledLogSpan("d")], compactSpans: []),
        ConsoleLine(stream: .monitor, text: "m1", prettySpans: [StyledLogSpan("m1-pretty")], compactSpans: [StyledLogSpan("m1")]),
        ConsoleLine(stream: .log, text: "l", prettySpans: [StyledLogSpan("l")], compactSpans: []),
        ConsoleLine(stream: .monitor, text: "m2", prettySpans: [StyledLogSpan("m2-pretty")], compactSpans: [StyledLogSpan("m2")]),
    ]

    func testShowsOnlyMonitorLinesInOrder() {
        let model = QemuMonitorPanelModel.make(lines: lines, capabilities: [.monitorCommands], status: .running)
        XCTAssertEqual(model.rows.map(\.id), [lines[1].id, lines[3].id])
        XCTAssertEqual(model.rows.first?.spans.map(\.text), ["m1-pretty"])
    }

    func testAvailabilityAndShortcutsFollowTheCapability() {
        let available = QemuMonitorPanelModel.make(lines: [], capabilities: [.monitorCommands], status: .running)
        XCTAssertTrue(available.isAvailable)
        XCTAssertEqual(available.shortcuts, QemuMonitorPanelModel.defaultShortcuts)

        let missing = QemuMonitorPanelModel.make(lines: lines, capabilities: [], status: .running)
        XCTAssertFalse(missing.isAvailable)
        XCTAssertFalse(missing.canExecute)
        XCTAssertTrue(missing.shortcuts.isEmpty)
    }

    func testCommandsRunOnlyWhileConnected() {
        XCTAssertTrue(QemuMonitorPanelModel.make(lines: [], capabilities: [.monitorCommands], status: .running).canExecute)
        XCTAssertTrue(QemuMonitorPanelModel.make(lines: [], capabilities: [.monitorCommands],
                                                 status: .paused(StopInfo(reason: .breakpointHit))).canExecute)
        XCTAssertFalse(QemuMonitorPanelModel.make(lines: [], capabilities: [.monitorCommands], status: .disconnected).canExecute)
    }

    func testPromptText() {
        XCTAssertEqual(QemuMonitorPanelModel.prompt, "(qemu)")
        XCTAssertEqual(QemuMonitorPanelModel.placeholder, "Enter QEMU monitor command…")
    }
}
