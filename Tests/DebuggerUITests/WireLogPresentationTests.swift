import XCTest
import DebuggerCore
@testable import DebuggerUI

final class WireLogPresentationTests: XCTestCase {
    private let lines: [ConsoleLine] = [
        ConsoleLine(stream: .target, text: "t", prettySpans: [StyledLogSpan("t")], compactSpans: []),
        ConsoleLine(stream: .wire, text: "w1", prettySpans: [StyledLogSpan("w1-pretty")], compactSpans: [StyledLogSpan("w1")]),
        ConsoleLine(stream: .log, text: "l", prettySpans: [StyledLogSpan("l")], compactSpans: []),
        ConsoleLine(stream: .wire, text: "w2", prettySpans: [StyledLogSpan("w2-pretty")], compactSpans: [StyledLogSpan("w2")]),
    ]

    func testShowsOnlyWireLinesInOrder() {
        let pretty = WireLogPanelModel.make(lines: lines, capabilities: [.wireTrafficLog], prettyPrint: true)
        XCTAssertEqual(pretty.rows.map(\.id), [lines[1].id, lines[3].id])
        XCTAssertEqual(pretty.rows.first?.spans.map(\.text), ["w1-pretty"])
        let compact = WireLogPanelModel.make(lines: lines, capabilities: [.wireTrafficLog], prettyPrint: false)
        XCTAssertEqual(compact.rows.first?.spans.map(\.text), ["w1"])
    }

    func testAvailableOnlyWhenTheBackendLogsTraffic() {
        XCTAssertTrue(WireLogPanelModel.make(lines: [], capabilities: [.wireTrafficLog], prettyPrint: true).isAvailable)
        XCTAssertFalse(WireLogPanelModel.make(lines: lines, capabilities: [.monitorCommands], prettyPrint: true).isAvailable)
    }
}
