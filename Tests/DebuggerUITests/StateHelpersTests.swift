import XCTest
import DebuggerCore
@testable import DebuggerUI

/// Pure helpers extracted from the session store.
final class StateHelpersTests: XCTestCase {
    // MARK: - VariableTree

    private func node(_ id: String, _ value: String = "0", children: [VariableNode]? = nil) -> VariableNode {
        VariableNode(id: id, name: id, typeName: "int", value: value, children: children)
    }

    func testReplacingChildrenFindsNestedNode() {
        let tree = [node("a", children: [node("a.b")]), node("c")]
        let kids = [node("a.b.x"), node("a.b.y")]
        let result = VariableTree.replacingChildren(in: tree, targetID: "a.b", children: kids)
        XCTAssertEqual(result[0].children?[0].children?.map(\.id), ["a.b.x", "a.b.y"])
        XCTAssertNil(result[1].children)
    }

    func testApplyingDeltasUpdatesAllLevels() {
        let tree = [node("a", "1", children: [node("a.b", "2")]), node("c", "3")]
        let result = VariableTree.applyingDeltas(to: tree, deltas: ["a.b": "20", "c": "30"])
        XCTAssertEqual(result[0].value, "1")
        XCTAssertEqual(result[0].children?[0].value, "20")
        XCTAssertEqual(result[1].value, "30")
    }

    // MARK: - HoverEvaluation

    func testHoverIdentifierAndPointerRules() {
        XCTAssertTrue(HoverEvaluation.isSimpleIdentifier("count"))
        XCTAssertFalse(HoverEvaluation.isSimpleIdentifier("p->next"))
        XCTAssertFalse(HoverEvaluation.isSimpleIdentifier("s.len"))
        XCTAssertFalse(HoverEvaluation.isSimpleIdentifier("buf[2]"))

        XCTAssertTrue(HoverEvaluation.mayBePointer(typeName: nil))
        XCTAssertTrue(HoverEvaluation.mayBePointer(typeName: "char *"))
        XCTAssertTrue(HoverEvaluation.mayBePointer(typeName: "int [4]"))
        XCTAssertFalse(HoverEvaluation.mayBePointer(typeName: "int"))
    }

    func testHoverEvaluationErrors() {
        XCTAssertTrue(HoverEvaluation.isEvaluationError("No symbol \"x\" in current context."))
        XCTAssertTrue(HoverEvaluation.isEvaluationError("Cannot access memory at address 0x0"))
        XCTAssertTrue(HoverEvaluation.isEvaluationError("error: use of undeclared identifier 'y'"))
        XCTAssertFalse(HoverEvaluation.isEvaluationError("42"))
    }

    func testHoverAddressExtraction() {
        XCTAssertEqual(HoverEvaluation.leadingHexAddress(in: " 0x7ffc1000 <buf>"), "0x7ffc1000")
        XCTAssertNil(HoverEvaluation.leadingHexAddress(in: "42"))
        XCTAssertNil(HoverEvaluation.leadingHexAddress(in: "0x"))

        XCTAssertEqual(HoverEvaluation.firstHexAddress(in: "(int *) 0x7ffc2000"), "0x7ffc2000")
        XCTAssertEqual(HoverEvaluation.firstHexAddress(in: "<0x1000>"), "0x1000")
        XCTAssertNil(HoverEvaluation.firstHexAddress(in: "no address here"))
    }

    // MARK: - DisassemblyItemQueries

    private func ins(_ addr: UInt64, file: String? = nil, line: Int? = nil) -> DisassemblyItem {
        DisassemblyItem(instruction: DisassemblyInstruction(address: Address(addr), opcodes: "90", fullText: "nop",
                                                            sourceFile: file, sourceLine: line))
    }

    func testSourceLocationOfInstructionAtPC() {
        let items = [ins(0x10, file: "/a.c", line: 3), ins(0x14)]
        XCTAssertEqual(DisassemblyItemQueries.sourceLocation(ofInstructionAt: Address(0x10), in: items)?.line, 3)
        XCTAssertNil(DisassemblyItemQueries.sourceLocation(ofInstructionAt: Address(0x14), in: items))
        XCTAssertNil(DisassemblyItemQueries.sourceLocation(ofInstructionAt: Address(0x99), in: items))
    }

    func testInstructionForSourceLineRespectsFile() {
        let items = [ins(0x10, file: "/src/b.c", line: 5), ins(0x20, file: "/src/a.c", line: 5), ins(0x30, line: 7)]
        XCTAssertEqual(DisassemblyItemQueries.instruction(forSourceLine: 5, file: "/src/a.c", in: items)?.address, Address(0x20))
        XCTAssertEqual(DisassemblyItemQueries.instruction(forSourceLine: 5, file: nil, in: items)?.address, Address(0x10))
        XCTAssertEqual(DisassemblyItemQueries.instruction(forSourceLine: 7, file: "/src/a.c", in: items)?.address, Address(0x30))
        XCTAssertNil(DisassemblyItemQueries.instruction(forSourceLine: 9, file: nil, in: items))
    }

    func testAnchorInstruction() {
        let items = [DisassemblyItem(sourceFile: "/a.c", line: 1), ins(0x10, line: 1), ins(0x20, line: 2)]
        XCTAssertEqual(DisassemblyItemQueries.anchorInstruction(forSourceLine: 2, in: items)?.address, Address(0x20))
        XCTAssertEqual(DisassemblyItemQueries.anchorInstruction(forSourceLine: 9, in: items)?.address, Address(0x10))
        XCTAssertEqual(DisassemblyItemQueries.anchorInstruction(forSourceLine: nil, in: items)?.address, Address(0x10))
        XCTAssertNil(DisassemblyItemQueries.anchorInstruction(forSourceLine: 1, in: []))
    }

    func testMissingBranchTargets() {
        func arrow(_ to: UInt64) -> BranchArrow {
            BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(to), sourceRow: 0, targetRow: nil,
                        lane: 0, kind: .call, evaluation: .taken)
        }
        let loaded = [ins(0x10), ins(0x14)]
        let arrows = [arrow(0x14), arrow(0), arrow(0x100), arrow(0x100), arrow(0x200), arrow(0x300), arrow(0x400), arrow(0x500)]
        XCTAssertEqual(DisassemblyItemQueries.missingBranchTargets(arrows: arrows, loaded: loaded),
                       [Address(0x100), Address(0x200), Address(0x300), Address(0x400)])
    }

    func testMergeOrdersDedupesAndKeepsHeaders() {
        let header = DisassemblyItem(sourceFile: "/a.c", line: 1)
        let blockA = [header, ins(0x20), ins(0x24)]
        let blockB = [ins(0x10), ins(0x20)]
        let merged = DisassemblyItemQueries.merge([blockA, blockB])
        XCTAssertEqual(merged.map(\.id), [ins(0x10).id, header.id, ins(0x20).id, ins(0x24).id])
    }
}
