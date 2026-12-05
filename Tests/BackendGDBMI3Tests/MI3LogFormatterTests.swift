import XCTest
import DebuggerCore
@testable import BackendGDBMI3

final class MI3LogFormatterTests: XCTestCase {
    private let formatter = MI3LogFormatter()

    private func kinds(_ spans: [StyledLogSpan], of text: String) -> [LogTokenKind] {
        spans.filter { $0.text == text }.map(\.kind)
    }

    func testIgnoresLinesWithoutItsTags() {
        XCTAssertNil(formatter.format("[DAP <<<] {}", timestamp: nil, prettyPrint: true))
        XCTAssertNil(formatter.format("(gdb) info registers", timestamp: nil, prettyPrint: true))
        XCTAssertNil(formatter.format("[MI3 >>>]no-space", timestamp: nil, prettyPrint: true))
    }

    func testTagsRoundTripThroughFormatter() {
        for direction in MI3LogFormatter.directions {
            let spans = formatter.format("\(MI3LogFormatter.tag(direction)) -exec-run", timestamp: nil, prettyPrint: false)
            XCTAssertEqual(spans?.first?.text, "[GDB/MI3]", direction)
        }
        let stderr = formatter.format("\(MI3LogFormatter.stderrTag) oops", timestamp: nil, prettyPrint: false)
        XCTAssertEqual(stderr.map(LogPrettyFormatter.renderPlain), "[GDB stderr] oops")
    }

    func testOutgoingCommandShowsTokenAndCommand() throws {
        let spans = try XCTUnwrap(formatter.format("[MI3 >>>] 12-break-insert -t main", timestamp: nil, prettyPrint: true))
        XCTAssertEqual(LogPrettyFormatter.renderPlain(spans), "[GDB/MI3] >>> #12 -break-insert -t main")
        XCTAssertEqual(kinds(spans, of: ">>>"), [.directionOut])
        XCTAssertEqual(kinds(spans, of: "-break-insert"), [.command])
        XCTAssertEqual(kinds(spans, of: "-t"), [.key])
    }

    func testResultRecordPrettyAndCompact() throws {
        let line = "[MI3 <<<] 12^done,bkpt={number=\"1\",addr=\"0x1000\"}"
        let pretty = try XCTUnwrap(formatter.format(line, timestamp: nil, prettyPrint: true))
        XCTAssertEqual(LogPrettyFormatter.renderPlain(pretty), """
            [GDB/MI3] <<< #12 ^done
              bkpt = {
                number = "1",
                addr = "0x1000"
              }
            """)
        XCTAssertEqual(kinds(pretty, of: "^done"), [.statusOK])
        XCTAssertEqual(kinds(pretty, of: "\"0x1000\""), [.address])

        let compact = try XCTUnwrap(formatter.format(line, timestamp: nil, prettyPrint: false))
        XCTAssertEqual(LogPrettyFormatter.renderPlain(compact),
                       "[GDB/MI3] <<< #12 ^done bkpt = {number = \"1\", addr = \"0x1000\"}")
    }

    func testRecordClassColors() throws {
        let error = try XCTUnwrap(formatter.format("[MI3 <<<] ^error,msg=\"x\"", timestamp: nil, prettyPrint: false))
        XCTAssertEqual(kinds(error, of: "^error"), [.statusError])
        let stopped = try XCTUnwrap(formatter.format("[MI3 <<<] *stopped,reason=\"exited\"", timestamp: nil, prettyPrint: false))
        XCTAssertEqual(kinds(stopped, of: "*stopped"), [.statusWarn])
        let notify = try XCTUnwrap(formatter.format("[MI3 <<<] =thread-group-added,id=\"i1\"", timestamp: nil, prettyPrint: false))
        XCTAssertEqual(kinds(notify, of: "=thread-group-added"), [.dimmed])
    }

    func testStreamRecordsAreUnescaped() throws {
        let spans = try XCTUnwrap(formatter.format("[MI3 <<<] ~\"Reading \\\"a.out\\\"\\n\"", timestamp: nil, prettyPrint: true))
        XCTAssertEqual(LogPrettyFormatter.renderPlain(spans), "[GDB/MI3] <<< ~console Reading \"a.out\"")
        XCTAssertEqual(kinds(spans, of: "~console "), [.badgeDebugger])
    }

    func testPromptAndErrorDirection() throws {
        let prompt = try XCTUnwrap(formatter.format("[MI3 <<<] (gdb)", timestamp: nil, prettyPrint: true))
        XCTAssertEqual(prompt.last, StyledLogSpan("(gdb)", kind: .prompt))
        let failure = try XCTUnwrap(formatter.format("[MI3 !!!] write failed", timestamp: nil, prettyPrint: true))
        XCTAssertEqual(failure.last, StyledLogSpan("write failed", kind: .statusError))
    }

    func testTimestampLeadsTheLine() throws {
        let spans = try XCTUnwrap(formatter.format("[MI3 <<<] (gdb)", timestamp: Date(), prettyPrint: true))
        XCTAssertEqual(spans.first?.kind, .timestamp)
    }
}
