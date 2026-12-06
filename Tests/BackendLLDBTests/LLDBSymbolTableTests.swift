import XCTest
import DebuggerCore
@testable import BackendLLDB

final class LLDBSymbolTableTests: XCTestCase {
    /// `image dump symtab` from lldb on a small arm64 binary (the first line's load address is blank).
    private let symtab = """
    Symtab, file = /tmp/demo/t, num_symbols = 7:
                   Debug symbol
                   |Synthetic symbol
                   ||Externally Visible
                   |||
    Index   UserID DSX Type            File Address/Value Load Address       Size               Flags      Name
    ------- ------ --- --------------- ------------------ ------------------ ------------------ ---------- ----------------------------------
    [    0]      2 D   SourceFile      0x0000000000000000                    Sibling -> [    6] 0x00640000 /tmp/demo/t.c
    [    1]      4 D   ObjectFile      0x000000006b1568c4                    0x0000000000000000 0x00660001 /tmp/t-d2f5a0.o
    [    2]      6 D X Code            0x0000000100000410 0x0000000100000410 0x000000000000002c 0x000f0000 add
    [    3]     10 D X Code            0x000000010000043c 0x000000010000843c 0x0000000000000024 0x000f0000 main
    [    4]     13 D X Data            0x0000000100004000                    0x0000000000000004 0x000f0000 counter
    [    5]     14 D   Data            0x0000000100004004 0x0000000100004004 0x0000000000000004 0x000e0000 hidden
    [    6]     16   X Data            0x0000000100000000 0x0000000100000000 0x0000000000000000 0x000f0010 _mh_execute_header
    """

    func testParsesCodeAndDataRows() {
        let symbols = LLDBSymbolTable.parseSymtab(symtab)
        XCTAssertEqual(symbols.map(\.name), ["add", "main", "counter", "hidden", "_mh_execute_header"])
        let byName = Dictionary(uniqueKeysWithValues: symbols.map { ($0.name, $0) })
        XCTAssertEqual(byName["add"]?.kind, .function)
        XCTAssertEqual(byName["add"]?.size, 0x2c)
        XCTAssertEqual(byName["add"]?.module, "t")
        XCTAssertEqual(byName["add"]?.isGlobal, true)
        XCTAssertEqual(byName["main"]?.address, Address(0x1_0000_843c), "load address preferred")
        XCTAssertEqual(byName["counter"]?.address, Address(0x1_0000_4000), "file address when not loaded")
        XCTAssertEqual(byName["counter"]?.kind, .variable)
        XCTAssertEqual(byName["hidden"]?.isGlobal, false)
        XCTAssertNil(byName["_mh_execute_header"]?.size, "zero size is unknown")
    }

    func testNeedsHeaderBeforeRows() {
        let rowsOnly = symtab.components(separatedBy: "\n").filter { $0.hasPrefix("[") }.joined(separator: "\n")
        XCTAssertTrue(LLDBSymbolTable.parseSymtab(rowsOnly).isEmpty)
    }

    func testMainModuleIsFirstImage() {
        let list = """
        [  0] /tmp/demo/t
        [  1] /usr/lib/libSystem.B.dylib
        """
        XCTAssertEqual(LLDBSymbolTable.mainModulePath(fromImageList: list), "/tmp/demo/t")
        XCTAssertNil(LLDBSymbolTable.mainModulePath(fromImageList: "error: no target"))
    }
}
