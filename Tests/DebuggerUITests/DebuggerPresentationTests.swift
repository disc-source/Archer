import XCTest
import DebuggerCore
@testable import DebuggerUI

final class DebuggerPresentationTests: XCTestCase {
    private let lines: [ConsoleLine] = [
        ConsoleLine(stream: .debugger, text: "d", prettySpans: [StyledLogSpan("d-pretty")], compactSpans: [StyledLogSpan("d-compact")]),
        ConsoleLine(stream: .monitor, text: "m", prettySpans: [StyledLogSpan("m-pretty")], compactSpans: [StyledLogSpan("m-compact")]),
        ConsoleLine(stream: .target, text: "t", prettySpans: [StyledLogSpan("t-pretty")], compactSpans: [StyledLogSpan("t-compact")]),
        ConsoleLine(stream: .log, text: "l", prettySpans: [StyledLogSpan("l-pretty")], compactSpans: [StyledLogSpan("l-compact")]),
        ConsoleLine(stream: .wire, text: "w", prettySpans: [StyledLogSpan("w-pretty")], compactSpans: [StyledLogSpan("w-compact")])
    ]

    private func streams(_ filter: DebuggerStreamFilter) -> [ConsoleStream] {
        DebuggerPanelModel.make(lines: lines, filter: filter, prettyPrint: true, debuggerName: "GDB").rows.map(\.stream)
    }

    // MARK: - Debugger tab

    func testDebuggerTabShowsOnlyDebuggerAndLogStreams() {
        XCTAssertEqual(streams(.all), [.debugger, .log])
        XCTAssertEqual(streams(.debugger), [.debugger])
        XCTAssertEqual(streams(.logs), [.log])
        XCTAssertEqual(DebuggerPanelModel.streams, [.debugger, .log])
    }

    func testPrettyPrintSelectsSpansAndKeepsIDs() {
        let pretty = DebuggerPanelModel.make(lines: lines, filter: .all, prettyPrint: true, debuggerName: "GDB")
        let compact = DebuggerPanelModel.make(lines: lines, filter: .all, prettyPrint: false, debuggerName: "GDB")
        XCTAssertEqual(pretty.rows.first?.spans.map(\.text), ["d-pretty"])
        XCTAssertEqual(compact.rows.first?.spans.map(\.text), ["d-compact"])
        XCTAssertEqual(pretty.rows.map(\.id), [lines[0].id, lines[3].id])
    }

    func testPromptFollowsTheSessionsDebugger() {
        let gdb = DebuggerPanelModel.make(lines: [], filter: .all, prettyPrint: true, debuggerName: "GDB")
        XCTAssertEqual(gdb.prompt, "(gdb)")
        XCTAssertEqual(gdb.placeholder, "Enter GDB command…")
        XCTAssertEqual(DebuggerPanelModel.make(lines: [], filter: .all, prettyPrint: true, debuggerName: "LLDB").prompt, "(lldb)")
        let none = DebuggerPanelModel.make(lines: [], filter: .all, prettyPrint: true, debuggerName: nil)
        XCTAssertEqual(none.prompt, "(debugger)")
        XCTAssertEqual(none.placeholder, "Enter debugger command…")
    }

    func testDebuggerTabTitleFollowsTheSessionsDebugger() {
        XCTAssertEqual(WorkspaceComponent.debugger.title(debuggerName: "LLDB"), "LLDB")
        XCTAssertEqual(WorkspaceComponent.debugger.title(debuggerName: nil), "Debugger")
        XCTAssertEqual(WorkspaceComponent.console.title(debuggerName: "LLDB"), "Console")
    }

    // MARK: - Console tab

    func testConsoleShowsOnlyTheProgramsOutput() {
        let model = ConsolePanelModel.make(lines: lines)
        XCTAssertEqual(model.rows.map(\.id), [lines[2].id])
        XCTAssertEqual(model.rows.first?.spans.map(\.text), ["t-compact"], "program output is shown as printed")
        XCTAssertEqual(ConsolePanelModel.streams, [.target])
    }
}
