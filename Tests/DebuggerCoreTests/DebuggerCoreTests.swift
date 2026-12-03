import XCTest
@testable import DebuggerCore

final class DebuggerCoreTests: XCTestCase {
    func testAddressParsingAndFormatting() {
        let addr = Address(hexString: "0xffff800000102400")
        XCTAssertNotNil(addr)
        XCTAssertEqual(addr?.rawValue, 0xffff800000102400)
        XCTAssertEqual(addr?.formattedHex(width: 16), "0xffff800000102400")
        XCTAssertEqual(Address(0x10).formattedHex(width: 8), "0x00000010")
        XCTAssertNil(Address(hexString: "not_hex"))
    }

    func testRegisterDiffAndFlagDecoding() {
        let prev = [
            RegisterValue(number: 0, name: "x0", rawHex: "0x1", group: .general),
            RegisterValue(number: 1, name: "x1", rawHex: "0x2", group: .general)
        ]
        let curr = [
            RegisterValue(number: 0, name: "x0", rawHex: "0x1", group: .general),
            RegisterValue(number: 1, name: "x1", rawHex: "0x9", group: .general)
        ]
        XCTAssertEqual(DiffEngine.changedRegisters(previous: prev, current: curr), ["x1"])

        let flags = RegisterClassifier.decodeFlags(value: 0x0000_0000_6000_03c5, architecture: .aarch64)
        XCTAssertEqual(flags.first(where: { $0.name == "Z" })?.isSet, true)
        XCTAssertEqual(flags.first(where: { $0.name == "C" })?.isSet, true)
        XCTAssertEqual(flags.first(where: { $0.name == "N" })?.isSet, false)
        XCTAssertEqual(RegisterClassifier.decodeAArch64ExceptionLevel(cpsr: 0x6000_03c5), "EL1h")
    }

    func testBranchAnalyzerJumpArrowsAndEvaluation() {
        let items: [DisassemblyItem] = [
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x1000), opcodes: "", fullText: "cmp x3, x2")),
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x1004), opcodes: "", fullText: "b.lo 0x1000 <loop>")),
            DisassemblyItem(instruction: DisassemblyInstruction(address: Address(0x1008), opcodes: "", fullText: "ret"))
        ]
        // C=0 means unsigned lower (b.lo is TAKEN)
        let regs = [RegisterValue(number: 33, name: "cpsr", rawHex: "0x800003c5", group: .flags)]
        let arrows = BranchAnalyzer.analyze(items: items, architecture: .aarch64, activePC: Address(0x1004), registers: regs)
        XCTAssertEqual(arrows.count, 1)
        XCTAssertEqual(arrows[0].sourceRow, 1)
        XCTAssertEqual(arrows[0].targetRow, 0)
        XCTAssertTrue(arrows[0].isBackward)
        XCTAssertEqual(arrows[0].evaluation, .taken)
    }

    func testNavigationHistoryBackAndForward() {
        var hist = NavigationHistory()
        hist.push(Address(0x1000))
        hist.push(Address(0x2000))
        hist.push(Address(0x3000))
        XCTAssertTrue(hist.canGoBack)
        XCTAssertFalse(hist.canGoForward)
        XCTAssertEqual(hist.goBack(), Address(0x2000))
        XCTAssertEqual(hist.goBack(), Address(0x1000))
        XCTAssertEqual(hist.goForward(), Address(0x2000))
    }
}
