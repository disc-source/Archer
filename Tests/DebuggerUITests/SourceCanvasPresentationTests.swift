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
        XCTAssertTrue(SourceCanvasViewModel.isViewingPCFile(activeFile: file, pcFile: file))
        XCTAssertFalse(SourceCanvasViewModel.isViewingPCFile(activeFile: file, pcFile: "/other.c"))
        XCTAssertFalse(SourceCanvasViewModel.isViewingPCFile(activeFile: nil, pcFile: nil))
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
            SourceCanvasViewModel.breakpointLines(activeFile: file, breakpoints: breakpoints, disassembly: disassembly),
            [10, 20]
        )
        XCTAssertEqual(SourceCanvasViewModel.breakpointLines(activeFile: nil, breakpoints: breakpoints, disassembly: disassembly), [])
    }

    func testInlineValuesSummariseFirstThreeLocals() {
        let locals = (1...4).map { VariableNode(id: "v\($0)", name: "v\($0)", typeName: "int", value: "\($0)") }
        XCTAssertEqual(SourceCanvasViewModel.inlineValues(line: 42, locals: locals), [42: "v1=1, v2=2, v3=3"])
        XCTAssertEqual(SourceCanvasViewModel.inlineValues(line: nil, locals: locals), [:])
        XCTAssertEqual(SourceCanvasViewModel.inlineValues(line: 42, locals: []), [:])
    }

    func testLocalsLineFollowsTheSelectedFrame() {
        let caller = SourceLocation(file: "kernel/main.c", fullPath: file, line: 24)
        // A frame with a location: its line, but only in its own file.
        XCTAssertEqual(SourceCanvasViewModel.localsLine(
            activeFile: file, viewingPCFile: true, pcLine: 9, frameIndex: 1, frameLocation: caller), 24)
        XCTAssertNil(SourceCanvasViewModel.localsLine(
            activeFile: "/other.c", viewingPCFile: false, pcLine: 9, frameIndex: 1, frameLocation: caller))
        XCTAssertNil(SourceCanvasViewModel.localsLine(
            activeFile: nil, viewingPCFile: false, pcLine: 9, frameIndex: 1, frameLocation: caller))
        // No location: the PC line, for the innermost frame only.
        XCTAssertEqual(SourceCanvasViewModel.localsLine(
            activeFile: file, viewingPCFile: true, pcLine: 9, frameIndex: 0, frameLocation: nil), 9)
        XCTAssertNil(SourceCanvasViewModel.localsLine(
            activeFile: file, viewingPCFile: false, pcLine: 9, frameIndex: 0, frameLocation: nil))
        XCTAssertNil(SourceCanvasViewModel.localsLine(
            activeFile: file, viewingPCFile: true, pcLine: 9, frameIndex: 1, frameLocation: nil))
    }

    func testCallerLocalsAreNotDrawnOnThePCLine() {
        // Stopped on line 9 (in add), with the caller main selected: main's locals go on its line 24.
        let lines = (1...30).map { "line \($0)" }
        let model = SourceCanvasViewModel.make(
            activeFile: file, pcFile: file, lines: lines, pcLine: 9, highlightedLine: 24, breakpoints: [],
            disassembly: [], locals: [VariableNode(id: "i", name: "i", typeName: "int", value: "7")],
            isPaused: true, activePC: nil, frameIndex: 1, threadID: nil,
            frameLocation: SourceLocation(file: "kernel/main.c", fullPath: file, line: 24))
        XCTAssertEqual(model.inlineAnnotations, [24: "   // i=7"])
        XCTAssertEqual(model.activeLine, 9)
    }

    func testHoverContextKeyChangesWithStopContext() {
        let base = SourceCanvasViewModel.hoverContextKey(activePC: Address(0x10), frameIndex: 0, threadID: "1", activeFile: file, locals: [])
        XCTAssertEqual(base, SourceCanvasViewModel.hoverContextKey(activePC: Address(0x10), frameIndex: 0, threadID: "1", activeFile: file, locals: []))
        XCTAssertNotEqual(base, SourceCanvasViewModel.hoverContextKey(activePC: Address(0x14), frameIndex: 0, threadID: "1", activeFile: file, locals: []))
        XCTAssertNotEqual(base, SourceCanvasViewModel.hoverContextKey(activePC: Address(0x10), frameIndex: 1, threadID: "1", activeFile: file, locals: []))
        XCTAssertNotEqual(base, SourceCanvasViewModel.hoverContextKey(activePC: Address(0x10), frameIndex: 0, threadID: "2", activeFile: file, locals: []))
    }

    func testMakeHidesPCLineOutsidePCFileAndMapsPausedToHover() {
        let lines = ["int main() {", "  return 0;", "}"]
        let elsewhere = SourceCanvasViewModel.make(
            activeFile: file, pcFile: "/other.c", lines: lines, pcLine: 2, highlightedLine: 3,
            breakpoints: [], disassembly: [], locals: [VariableNode(id: "x", name: "x", typeName: "int", value: "1")],
            isPaused: true, activePC: nil, frameIndex: 0, threadID: nil)
        XCTAssertNil(elsewhere.activeLine)
        XCTAssertEqual(elsewhere.inlineAnnotations, [:])
        XCTAssertEqual(elsewhere.highlightedLine, 3)
        XCTAssertTrue(elsewhere.isHoverEnabled)
        XCTAssertEqual(elsewhere.document.path, file)

        let atPC = SourceCanvasViewModel.make(
            activeFile: file, pcFile: file, lines: lines, pcLine: 2, highlightedLine: nil,
            breakpoints: [], disassembly: [], locals: [], isPaused: false, activePC: nil, frameIndex: 0, threadID: nil)
        XCTAssertEqual(atPC.activeLine, 2)
        XCTAssertFalse(atPC.isHoverEnabled)
        XCTAssertTrue(atPC.canAddWatch)

        XCTAssertEqual(SourceCanvasViewModel.make(
            activeFile: nil, pcFile: nil, lines: [], pcLine: nil, highlightedLine: nil, breakpoints: [],
            disassembly: [], locals: [], isPaused: false, activePC: nil, frameIndex: 0, threadID: nil).document.path, "")
    }

    func testInlineAnnotationIsFormattedForTheGhostText() {
        let model = SourceCanvasViewModel.make(
            activeFile: file, pcFile: file, lines: ["a", "b"], pcLine: 2, highlightedLine: nil, breakpoints: [],
            disassembly: [], locals: [VariableNode(id: "i", name: "i", typeName: "int", value: "1")],
            isPaused: true, activePC: nil, frameIndex: 0, threadID: nil)
        XCTAssertEqual(model.inlineAnnotations, [2: "   // i=1"])
    }

    // MARK: - Canvas helpers

    func testScrollTargetFollowsTheHighlightedOrPCLine() {
        func model(path: String = "/src/kernel/main.c", pc: Int?, highlighted: Int?) -> SourceCanvasViewModel {
            SourceCanvasViewModel.make(
                activeFile: path, pcFile: pc == nil ? nil : path, lines: (1...40).map { "l\($0)" }, pcLine: pc,
                highlightedLine: highlighted, breakpoints: [], disassembly: [], locals: [],
                isPaused: true, activePC: nil, frameIndex: 0, threadID: nil)
        }
        let atStop = model(pc: 22, highlighted: 22)
        // A new stop moves the PC.
        XCTAssertEqual(SourceCanvasLayout.scrollTarget(from: model(pc: 9, highlighted: 9), to: atStop), 22)
        // Selecting a caller frame moves only the highlight.
        XCTAssertEqual(SourceCanvasLayout.scrollTarget(from: atStop, to: model(pc: 22, highlighted: 35)), 35)
        // A stop without source: no PC line, the nearest caller highlighted.
        XCTAssertEqual(SourceCanvasLayout.scrollTarget(from: atStop, to: model(pc: nil, highlighted: 9)), 9)
        // A fresh view (empty model) scrolls to the line straight away.
        XCTAssertEqual(SourceCanvasLayout.scrollTarget(
            from: model(path: "", pc: nil, highlighted: nil), to: model(pc: nil, highlighted: 24)), 24)
        // Nothing moved, or nothing to follow.
        XCTAssertNil(SourceCanvasLayout.scrollTarget(from: atStop, to: atStop))
        XCTAssertNil(SourceCanvasLayout.scrollTarget(from: atStop, to: model(pc: nil, highlighted: nil)))
    }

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

    func testContextMenu() {
        let doc = SourceDocumentViewModel(path: file, lines: ["int x;", "p->next = 0;"])
        let target = SourceHoverTarget(row: 1, range: NSRange(location: 3, length: 4), expression: "p->next")

        let add = SourceCanvasViewModel(document: doc).contextMenu(line: 2, target: target)
        XCTAssertEqual(add, [
            .item(title: "Add Breakpoint (Line 2)", action: .toggleBreakpoint(line: 2)),
            .item(title: "Add Watch for \"p->next\"", action: .addWatch(expression: "p->next")),
            .separator,
            .item(title: "Copy Line", action: .copyToPasteboard("p->next = 0;"))
        ])

        let remove = SourceCanvasViewModel(document: doc, breakpointLines: [1]).contextMenu(line: 1, target: nil)
        XCTAssertEqual(remove.first, .item(title: "Remove Breakpoint (Line 1)", action: .toggleBreakpoint(line: 1)))
        XCTAssertEqual(remove.count, 3)                       // no watch without an expression

        let noWatch = SourceCanvasViewModel(document: doc, canAddWatch: false).contextMenu(line: 2, target: target)
        XCTAssertFalse(noWatch.contains { if case .item(_, .addWatch) = $0 { return true }; return false })
        XCTAssertFalse(SourceCanvasViewModel(document: doc).contextMenu(line: 9, target: nil)
            .contains { if case .item(_, .copyToPasteboard) = $0 { return true }; return false })
    }

    // MARK: - Document

    func testDocumentSpansUseLanguageFromPath() {
        let line = "int x = 42; // note"
        let doc = SourceDocumentViewModel(path: "/a/b.c", lines: [line])
        let expected = SourceSyntaxHighlighter.tokenize(line: line, language: .c)
        XCTAssertEqual(doc.spans(atRow: 0).map(\.range), expected.map(\.range))
        XCTAssertEqual(doc.spans(atRow: 0).map(\.style), expected.map { SourceTokenStyle($0.kind) })
        XCTAssertTrue(doc.spans(atRow: 0).contains { $0.style == .comment })
        XCTAssertEqual(doc.spans(atRow: 0), doc.spans(atRow: 0))   // remembered result is stable
        XCTAssertEqual(doc.spans(atRow: 5), [])
    }

    func testDocumentHoverTargets() {
        let doc = SourceDocumentViewModel(path: "/a/b.c", lines: ["ctx->stats.count++;", "foo(1);"])
        let target = doc.hoverTarget(atRow: 0, utf16Offset: 13)          // inside "count"
        XCTAssertEqual(target?.expression, "ctx->stats.count")
        XCTAssertEqual(target?.range, NSRange(location: 11, length: 5))
        XCTAssertEqual(target?.row, 0)
        XCTAssertNil(doc.hoverTarget(atRow: 1, utf16Offset: 1))          // function call
        XCTAssertNil(doc.hoverTarget(atRow: 4, utf16Offset: 0))
    }

    func testDocumentEquality() {
        XCTAssertEqual(SourceDocumentViewModel(path: "/a.c", lines: ["x"]), SourceDocumentViewModel(path: "/a.c", lines: ["x"]))
        XCTAssertNotEqual(SourceDocumentViewModel(path: "/a.c", lines: ["x"]), SourceDocumentViewModel(path: "/a.c", lines: ["y"]))
        XCTAssertNotEqual(SourceDocumentViewModel(path: "/a.c", lines: ["x"]), SourceDocumentViewModel(path: "/b.c", lines: ["x"]))
    }

    func testHoverCardContent() {
        let long = String(repeating: "a", count: 300)
        let card = SourceHoverCardViewModel(result: EvalResult(
            expression: "p", value: long, typeName: "", address: "0x1000", dereferencedValue: ""))
        XCTAssertEqual(card.value, String(repeating: "a", count: 240) + "…")
        XCTAssertNil(card.dereferenced)
        XCTAssertNil(card.typeName)
        XCTAssertEqual(card.address, "0x1000")

        let short = SourceHoverCardViewModel(result: EvalResult(expression: "i", value: "5", typeName: "int", dereferencedValue: "7"))
        XCTAssertEqual(short.value, "5")
        XCTAssertEqual(short.dereferenced, "7")
        XCTAssertEqual(short.typeName, "int")
        XCTAssertNil(short.address)
    }
}
