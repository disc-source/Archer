import XCTest
import DebuggerCore
@testable import DebuggerUI

final class SourceCanvasPresentationTests: XCTestCase {
    private let file = "/src/kernel/main.c"

    private func instruction(_ addr: UInt64, file: String?, line: Int?) -> DisassemblyItem {
        DisassemblyItem(instruction: DisassemblyInstruction(
            address: Address(addr), opcodes: "90", fullText: "nop", sourceFile: file, sourceLine: line))
    }

    // MARK: - Model

    func testIsViewingPCFile() {
        XCTAssertTrue(SourceCanvasModel.isViewingPCFile(activeFile: file, pcFile: file))
        XCTAssertFalse(SourceCanvasModel.isViewingPCFile(activeFile: file, pcFile: "/other.c"))
        XCTAssertFalse(SourceCanvasModel.isViewingPCFile(activeFile: nil, pcFile: nil))
    }

    func testBreakpointLinesFromSourceAndAddressBreakpoints() {
        let breakpoints = [
            Breakpoint(id: "1", kind: .software, location: SourceLocation(file: "kernel/main.c", line: 10), originalLocation: "main.c:10"),
            Breakpoint(id: "2", kind: .software, location: SourceLocation(file: "other.c", line: 99), originalLocation: "other.c:99"),
            Breakpoint(id: "3", kind: .hardware, address: Address(0x2000), originalLocation: "*0x2000"),
            Breakpoint(id: "4", kind: .hardware, address: Address(0x3000), originalLocation: "*0x3000")
        ]
        let disassembly = [
            instruction(0x2000, file: "kernel/main.c", line: 20),   // maps into the active file
            instruction(0x3000, file: "other.c", line: 30)          // different file: ignored
        ]
        XCTAssertEqual(
            SourceCanvasModel.breakpointLines(activeFile: file, breakpoints: breakpoints, disassembly: disassembly),
            [10, 20]
        )
        XCTAssertEqual(SourceCanvasModel.breakpointLines(activeFile: nil, breakpoints: breakpoints, disassembly: disassembly), [])
    }

    func testInlineValuesSummariseFirstThreeLocalsOnPCLine() {
        let locals = (1...4).map { VariableNode(id: "v\($0)", name: "v\($0)", typeName: "int", value: "\($0)") }
        XCTAssertEqual(SourceCanvasModel.inlineValues(viewingPCFile: true, pcLine: 42, locals: locals),
                       [42: "v1=1, v2=2, v3=3"])
        XCTAssertEqual(SourceCanvasModel.inlineValues(viewingPCFile: false, pcLine: 42, locals: locals), [:])
        XCTAssertEqual(SourceCanvasModel.inlineValues(viewingPCFile: true, pcLine: nil, locals: locals), [:])
        XCTAssertEqual(SourceCanvasModel.inlineValues(viewingPCFile: true, pcLine: 42, locals: []), [:])
    }

    func testHoverContextKeyChangesWithStopContext() {
        let base = SourceCanvasModel.hoverContextKey(activePC: Address(0x10), frameIndex: 0, threadID: "1", activeFile: file, locals: [])
        XCTAssertEqual(base, SourceCanvasModel.hoverContextKey(activePC: Address(0x10), frameIndex: 0, threadID: "1", activeFile: file, locals: []))
        XCTAssertNotEqual(base, SourceCanvasModel.hoverContextKey(activePC: Address(0x14), frameIndex: 0, threadID: "1", activeFile: file, locals: []))
        XCTAssertNotEqual(base, SourceCanvasModel.hoverContextKey(activePC: Address(0x10), frameIndex: 1, threadID: "1", activeFile: file, locals: []))
        XCTAssertNotEqual(base, SourceCanvasModel.hoverContextKey(activePC: Address(0x10), frameIndex: 0, threadID: "2", activeFile: file, locals: []))
    }

    func testMakeHidesPCLineOutsidePCFileAndMapsPausedToHover() {
        let lines = ["int main() {", "  return 0;", "}"]
        let elsewhere = SourceCanvasModel.make(
            activeFile: file, pcFile: "/other.c", lines: lines, pcLine: 2, highlightedLine: 3,
            breakpoints: [], disassembly: [], locals: [VariableNode(id: "x", name: "x", typeName: "int", value: "1")],
            isPaused: true, activePC: nil, frameIndex: 0, threadID: nil)
        XCTAssertNil(elsewhere.activeLine)
        XCTAssertEqual(elsewhere.inlineValues, [:])
        XCTAssertEqual(elsewhere.highlightedLine, 3)
        XCTAssertTrue(elsewhere.isHoverEnabled)
        XCTAssertEqual(elsewhere.filePath, file)

        let atPC = SourceCanvasModel.make(
            activeFile: file, pcFile: file, lines: lines, pcLine: 2, highlightedLine: nil,
            breakpoints: [], disassembly: [], locals: [], isPaused: false, activePC: nil, frameIndex: 0, threadID: nil)
        XCTAssertEqual(atPC.activeLine, 2)
        XCTAssertFalse(atPC.isHoverEnabled)

        XCTAssertEqual(SourceCanvasModel.make(
            activeFile: nil, pcFile: nil, lines: [], pcLine: nil, highlightedLine: nil, breakpoints: [],
            disassembly: [], locals: [], isPaused: false, activePC: nil, frameIndex: 0, threadID: nil).filePath, "")
    }

    // MARK: - Canvas helpers

    func testLayoutHelpers() {
        XCTAssertEqual(SourceCanvasLayout.gutterDigitCount(lineCount: 0), 3)
        XCTAssertEqual(SourceCanvasLayout.gutterDigitCount(lineCount: 999), 3)
        XCTAssertEqual(SourceCanvasLayout.gutterDigitCount(lineCount: 12_345), 5)

        XCTAssertEqual(SourceCanvasLayout.maxLineLength(["ab", "abcd"]), 4)
        XCTAssertEqual(SourceCanvasLayout.maxLineLength([String(repeating: "x", count: 1_000)]), 400)

        XCTAssertEqual(SourceCanvasLayout.row(atY: 0, rowHeight: 20, lineCount: 3), 0)
        XCTAssertEqual(SourceCanvasLayout.row(atY: 59.9, rowHeight: 20, lineCount: 3), 2)
        XCTAssertNil(SourceCanvasLayout.row(atY: 60, rowHeight: 20, lineCount: 3))
        XCTAssertNil(SourceCanvasLayout.row(atY: -25, rowHeight: 20, lineCount: 3))
    }

    func testContextMenuModel() {
        let add = SourceContextMenuModel(line: 7, hasBreakpoint: false, expression: "ptr->next", canAddWatch: true)
        XCTAssertEqual(add.breakpointTitle, "Add Breakpoint (Line 7)")
        XCTAssertEqual(add.watchTitle, "Add Watch for \"ptr->next\"")

        let remove = SourceContextMenuModel(line: 7, hasBreakpoint: true, expression: nil, canAddWatch: true)
        XCTAssertEqual(remove.breakpointTitle, "Remove Breakpoint (Line 7)")
        XCTAssertNil(remove.watchTitle)

        XCTAssertNil(SourceContextMenuModel(line: 1, hasBreakpoint: false, expression: "x", canAddWatch: false).watchTitle)
    }

    func testHoverCardContent() {
        let long = String(repeating: "a", count: 300)
        let card = SourceHoverCardContent(result: EvalResult(
            expression: "p", value: long, typeName: "", address: "0x1000", dereferencedValue: ""))
        XCTAssertEqual(card.value, String(repeating: "a", count: 240) + "…")
        XCTAssertNil(card.dereferenced)
        XCTAssertNil(card.typeName)
        XCTAssertEqual(card.address, "0x1000")

        let short = SourceHoverCardContent(result: EvalResult(expression: "i", value: "5", typeName: "int", dereferencedValue: "7"))
        XCTAssertEqual(short.value, "5")
        XCTAssertEqual(short.dereferenced, "7")
        XCTAssertEqual(short.typeName, "int")
        XCTAssertNil(short.address)
    }
}
