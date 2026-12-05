import XCTest
import DebuggerCore
@testable import DebuggerUI

final class ConsolePresentationTests: XCTestCase {
    private let lines: [ConsoleLine] = [
        ConsoleLine(stream: .debugger, text: "d", prettySpans: [StyledLogSpan("d-pretty")], compactSpans: [StyledLogSpan("d-compact")]),
        ConsoleLine(stream: .monitor, text: "m", prettySpans: [StyledLogSpan("m-pretty")], compactSpans: [StyledLogSpan("m-compact")]),
        ConsoleLine(stream: .target, text: "t", prettySpans: [StyledLogSpan("t-pretty")], compactSpans: [StyledLogSpan("t-compact")]),
        ConsoleLine(stream: .log, text: "l", prettySpans: [StyledLogSpan("l-pretty")], compactSpans: [StyledLogSpan("l-compact")])
    ]

    private func streams(_ filter: ConsoleStreamFilter) -> [ConsoleStream] {
        ConsolePanelModel.make(lines: lines, filter: filter, prettyPrint: true, supportsMonitor: false).rows.map(\.stream)
    }

    func testStreamFilters() {
        XCTAssertEqual(streams(.all), [.debugger, .monitor, .target, .log])
        XCTAssertEqual(streams(.debugger), [.debugger, .monitor])
        XCTAssertEqual(streams(.target), [.target])
        XCTAssertEqual(streams(.logs), [.log])
    }

    func testPrettyPrintSelectsSpansAndKeepsIDs() {
        let pretty = ConsolePanelModel.make(lines: lines, filter: .all, prettyPrint: true, supportsMonitor: false)
        let compact = ConsolePanelModel.make(lines: lines, filter: .all, prettyPrint: false, supportsMonitor: false)
        XCTAssertEqual(pretty.rows.first?.spans.map(\.text), ["d-pretty"])
        XCTAssertEqual(compact.rows.first?.spans.map(\.text), ["d-compact"])
        XCTAssertEqual(pretty.rows.map(\.id), lines.map(\.id))
    }

    func testMonitorShortcutsDependOnCapability() {
        XCTAssertEqual(
            ConsolePanelModel.make(lines: [], filter: .all, prettyPrint: true, supportsMonitor: true).monitorShortcuts,
            ConsolePanelModel.defaultMonitorShortcuts
        )
        XCTAssertTrue(ConsolePanelModel.make(lines: [], filter: .all, prettyPrint: true, supportsMonitor: false).monitorShortcuts.isEmpty)
    }

    func testInputModePromptAndPlaceholder() {
        XCTAssertEqual(ConsoleInputMode.debugger.prompt, "(gdb)")
        XCTAssertEqual(ConsoleInputMode.monitor.prompt, "(qemu)")
        XCTAssertEqual(ConsoleInputMode.debugger.placeholder, "Enter debugger command…")
        XCTAssertEqual(ConsoleInputMode.monitor.placeholder, "Enter QEMU monitor command…")
    }
}
