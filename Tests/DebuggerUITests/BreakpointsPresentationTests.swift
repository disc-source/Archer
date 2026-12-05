import XCTest
import DebuggerCore
@testable import DebuggerUI

final class BreakpointsPresentationTests: XCTestCase {
    func testRowModelFromBreakpoint() {
        let bp = Breakpoint(id: "3", kind: .hardware, address: Address(0x1000), symbol: "kmain",
                            originalLocation: "*0x1000", enabled: false, condition: "i == 5", hitCount: 7, logMessage: "")
        let row = BreakpointRowModel(breakpoint: bp)
        XCTAssertEqual(row.idLabel, "#3")
        XCTAssertTrue(row.isHardware)
        XCTAssertEqual(row.title, "kmain")
        XCTAssertEqual(row.addressText, Address(0x1000).shortHex)
        XCTAssertEqual(row.conditionBadge, "if i == 5")
        XCTAssertNil(row.logText)
        XCTAssertEqual(row.hitsText, "hits: 7")
        XCTAssertFalse(row.isEnabled)
        XCTAssertEqual(row.editableCondition, "i == 5")
    }

    func testRowModelFallbacks() {
        let bp = Breakpoint(id: "4", kind: .logpoint, originalLocation: "mmu.c:19", condition: "", logMessage: "va={va}")
        let row = BreakpointRowModel(breakpoint: bp)
        XCTAssertFalse(row.isHardware)
        XCTAssertEqual(row.title, "mmu.c:19")
        XCTAssertNil(row.addressText)
        XCTAssertNil(row.conditionBadge)
        XCTAssertEqual(row.logText, "log: va={va}")
        XCTAssertEqual(row.editableCondition, "")
    }

    func testDraftSpecValidationAndTrimming() {
        XCTAssertNil(BreakpointDraft(location: "   ").spec)

        let spec = BreakpointDraft(kind: .software, location: "  kmain ", condition: "  ", logMessage: "ignored").spec
        XCTAssertEqual(spec, BreakpointSpec(kind: .software, location: "kmain", condition: nil, logMessage: nil))

        let logSpec = BreakpointDraft(kind: .logpoint, location: "mmu.c:19", condition: " x > 1 ", logMessage: " hi ").spec
        XCTAssertEqual(logSpec, BreakpointSpec(kind: .logpoint, location: "mmu.c:19", condition: "x > 1", logMessage: "hi"))
    }

    func testDraftResetKeepsKind() {
        var draft = BreakpointDraft(kind: .watchWrite, location: "x", condition: "c", logMessage: "m")
        draft.reset()
        XCTAssertEqual(draft, BreakpointDraft(kind: .watchWrite))
        XCTAssertFalse(draft.showsLogMessage)
        XCTAssertTrue(BreakpointDraft(kind: .logpoint).showsLogMessage)
    }
}
