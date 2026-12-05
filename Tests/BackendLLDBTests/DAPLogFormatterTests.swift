import XCTest
import DebuggerCore
@testable import BackendLLDB

final class DAPLogFormatterTests: XCTestCase {
    private let formatter = DAPLogFormatter()

    private func kinds(_ spans: [StyledLogSpan], of text: String) -> [LogTokenKind] {
        spans.filter { $0.text == text }.map(\.kind)
    }

    func testIgnoresLinesWithoutItsTags() {
        XCTAssertNil(formatter.format("[MI3 <<<] ^done", timestamp: nil, prettyPrint: true))
        XCTAssertNil(formatter.format("{\"type\":\"event\"}", timestamp: nil, prettyPrint: true))
    }

    func testTagsRoundTripThroughFormatter() {
        for direction in DAPLogFormatter.directions {
            let spans = formatter.format("\(DAPLogFormatter.tag(direction)) {}", timestamp: nil, prettyPrint: false)
            XCTAssertEqual(spans?.first?.text, "[LLDB/DAP]", direction)
        }
        let stderr = formatter.format("\(DAPLogFormatter.stderrTag) oops", timestamp: nil, prettyPrint: false)
        XCTAssertEqual(stderr.map(LogPrettyFormatter.renderPlain), "[LLDB stderr] oops")
    }

    func testRequestSummaryAndCompactBody() throws {
        let line = "[DAP >>>] {\"seq\":3,\"type\":\"request\",\"command\":\"launch\",\"arguments\":{\"pc\":\"0x1000\"}}"
        let spans = try XCTUnwrap(formatter.format(line, timestamp: nil, prettyPrint: false))
        XCTAssertEqual(LogPrettyFormatter.renderPlain(spans),
                       "[LLDB/DAP] >>> req #3  launch  {\"arguments\": {\"pc\": \"0x1000\"}, \"command\": \"launch\", \"seq\": 3, \"type\": \"request\"}")
        XCTAssertEqual(kinds(spans, of: "launch"), [.command])
        XCTAssertEqual(kinds(spans, of: "\"0x1000\""), [.address])
    }

    func testFailedResponseShowsMessage() throws {
        let line = "[DAP <<<] {\"type\":\"response\",\"request_seq\":3,\"command\":\"launch\",\"success\":false,\"message\":\"nope\"}"
        let spans = try XCTUnwrap(formatter.format(line, timestamp: nil, prettyPrint: true))
        XCTAssertEqual(kinds(spans, of: "ERROR"), [.statusError])
        XCTAssertEqual(kinds(spans, of: " (nope)"), [.statusError])
        XCTAssertTrue(LogPrettyFormatter.renderPlain(spans).hasPrefix("[LLDB/DAP] <<< res #3  launch  ERROR (nope)\n  {\n"))
    }

    func testStoppedEventShowsReason() throws {
        let line = "[DAP <<<] {\"type\":\"event\",\"event\":\"stopped\",\"body\":{\"reason\":\"breakpoint\"}}"
        let spans = try XCTUnwrap(formatter.format(line, timestamp: nil, prettyPrint: false))
        XCTAssertEqual(kinds(spans, of: "stopped"), [.statusWarn])
        XCTAssertTrue(LogPrettyFormatter.renderPlain(spans).hasPrefix("[LLDB/DAP] <<< evt  stopped (reason: breakpoint)"))
    }

    func testNonJSONPayloadIsHighlightedInline() throws {
        let spans = try XCTUnwrap(formatter.format("[DAP <<<] not json at 0xdead", timestamp: nil, prettyPrint: true))
        XCTAssertEqual(kinds(spans, of: "0xdead"), [.address])
        let failure = try XCTUnwrap(formatter.format("[DAP !!!] broken pipe", timestamp: nil, prettyPrint: true))
        XCTAssertEqual(failure.last, StyledLogSpan("broken pipe", kind: .statusError))
    }
}
