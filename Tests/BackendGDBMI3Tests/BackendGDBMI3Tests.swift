import XCTest
@testable import BackendGDBMI3
import DebuggerCore

final class BackendGDBMI3Tests: XCTestCase {
    let parser = MI3Parser()

    func testParseStoppedExecAsyncRecord() {
        let wire = #"*stopped,reason="breakpoint-hit",disp="keep",bkptno="1",frame={addr="0x0000555555555153",func="main",args=[],file="/tmp/test.c",fullname="/tmp/test.c",line="2",arch="i386:x86-64"},thread-id="1",stopped-threads="all",core="1""#
        let record = parser.parseLine(wire)
        guard case .execAsync(let token, let cls, let results) = record else {
            return XCTFail("Expected execAsync record")
        }
        XCTAssertNil(token)
        XCTAssertEqual(cls, "stopped")
        XCTAssertEqual(results["reason"]?.stringValue, "breakpoint-hit")
        XCTAssertEqual(results["bkptno"]?.stringValue, "1")
        XCTAssertEqual(results["frame"]?["func"]?.stringValue, "main")
        XCTAssertEqual(results["frame"]?["addr"]?.stringValue, "0x0000555555555153")
    }

    func testParseMixedDisassemblyNamedList() {
        let wire = #"4^done,asm_insns=[src_and_asm_line={line="2",file="/tmp/test.c",fullname="/tmp/test.c",line_asm_insn=[{address="0x000055555555514b",func-name="main",offset="4",opcodes="55",inst="push   %rbp"},{address="0x000055555555514c",func-name="main",offset="5",opcodes="48 89 e5",inst="mov    %rsp,%rbp"}]}]"#
        let record = parser.parseLine(wire)
        guard case .result(let token, let cls, let results) = record else {
            return XCTFail("Expected result record")
        }
        XCTAssertEqual(token, 4)
        XCTAssertEqual(cls, "done")
        let named = results["asm_insns"]?.namedListValue
        XCTAssertEqual(named?.count, 1)
        let insns = named?.first?.1["line_asm_insn"]?.listValue
        XCTAssertEqual(insns?.count, 2)
        XCTAssertEqual(insns?.first?["opcodes"]?.stringValue, "55")
        XCTAssertEqual(insns?.last?["inst"]?.stringValue, "mov    %rsp,%rbp")
    }

    func testParseMemoryBytesAndConsoleStreamEscapes() {
        let memWire = #"7^done,memory=[{begin="0x00007fffffffe260",offset="0x0000000000000000",end="0x00007fffffffe270",contents="50e3ffffff7f0000"}]"#
        guard case .result(let tok, _, let res) = parser.parseLine(memWire) else {
            return XCTFail("Expected result")
        }
        XCTAssertEqual(tok, 7)
        XCTAssertEqual(res["memory"]?.listValue?.first?["contents"]?.stringValue, "50e3ffffff7f0000")

        let streamWire = #"~"Breakpoint 1, \"main\" ()\n""#
        guard case .consoleStream(let text) = parser.parseLine(streamWire) else {
            return XCTFail("Expected console stream")
        }
        XCTAssertEqual(text, "Breakpoint 1, \"main\" ()\n")
    }

    func testConnectionReportsMissingGDBBinary() async {
        let backend = GDBMI3Backend()
        let config = TargetConnectionConfig(
            backendID: "gdb-mi3",
            transport: .remoteTCP,
            gdbBinaryPath: "/nonexistent/path/to/gdb"
        )
        let result = await backend.testConnection(config: config)
        XCTAssertFalse(result.success)
        XCTAssertEqual(result.checks.first?.label, "GDB Binary")
        XCTAssertEqual(result.checks.first?.passed, false)
    }
}
