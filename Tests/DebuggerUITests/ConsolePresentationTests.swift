import XCTest
import DebuggerCore
@testable import DebuggerUI

final class ConsolePresentationTests: XCTestCase {
    private let lines: [ConsoleLine] = [
        ConsoleLine(stream: .debugger, text: "d", prettySpans: [StyledLogSpan("d-pretty")], compactSpans: [StyledLogSpan("d-compact")]),
        ConsoleLine(stream: .monitor, text: "m", prettySpans: [StyledLogSpan("m-pretty")], compactSpans: [StyledLogSpan("m-compact")]),
        ConsoleLine(stream: .target, text: "t", prettySpans: [StyledLogSpan("t-pretty")], compactSpans: [StyledLogSpan("t-compact")]),
        ConsoleLine(stream: .log, text: "l", prettySpans: [StyledLogSpan("l-pretty")], compactSpans: [StyledLogSpan("l-compact")]),
        ConsoleLine(stream: .wire, text: "w", prettySpans: [StyledLogSpan("w-pretty")], compactSpans: [StyledLogSpan("w-compact")])
    ]

    private func streams(_ filter: ConsoleStreamFilter) -> [ConsoleStream] {
        ConsolePanelModel.make(lines: lines, filter: filter, prettyPrint: true).rows.map(\.stream)
    }

    func testStreamFiltersNeverShowMonitorOrWireTraffic() {
        XCTAssertEqual(streams(.all), [.debugger, .target, .log])
        XCTAssertEqual(streams(.debugger), [.debugger])
        XCTAssertEqual(streams(.target), [.target])
        XCTAssertEqual(streams(.logs), [.log])
    }

    func testPrettyPrintSelectsSpansAndKeepsIDs() {
        let pretty = ConsolePanelModel.make(lines: lines, filter: .all, prettyPrint: true)
        let compact = ConsolePanelModel.make(lines: lines, filter: .all, prettyPrint: false)
        XCTAssertEqual(pretty.rows.first?.spans.map(\.text), ["d-pretty"])
        XCTAssertEqual(compact.rows.first?.spans.map(\.text), ["d-compact"])
        XCTAssertEqual(pretty.rows.map(\.id), lines.filter { $0.stream != .monitor && $0.stream != .wire }.map(\.id))
    }

    func testPromptAndClearedStreams() {
        XCTAssertEqual(ConsolePanelModel.prompt, "(gdb)")
        XCTAssertEqual(ConsolePanelModel.placeholder, "Enter debugger command…")
        XCTAssertFalse(ConsolePanelModel.streams.contains(.monitor))
        XCTAssertFalse(ConsolePanelModel.streams.contains(.wire))
    }
}
