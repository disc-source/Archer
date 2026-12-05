import XCTest
import DebuggerCore
@testable import DebuggerUI

final class RegistersPresentationTests: XCTestCase {
    private var sampleX86Registers: [RegisterValue] {
        [
            RegisterValue(number: 0, name: "rax", rawHex: "0x7fff5fbff8a0", group: .general),
            RegisterValue(number: 1, name: "rbx", rawHex: "0xfff", group: .general),
            RegisterValue(number: 2, name: "rflags", rawHex: "0x246", group: .flags),
            RegisterValue(number: 3, name: "xmm0", rawHex: "{v4_float = {0x0, 0x0, 0x0, 0x0}}", group: .simd)
        ]
    }

    func testRegistersPanelModelFilteringAndChanged() {
        let all = RegistersPanelModel.make(registers: sampleX86Registers, changedNames: ["rax"], architecture: .x86_64, filter: nil)
        XCTAssertEqual(all.rows.map(\.name), ["rax", "rbx", "rflags", "xmm0"])
        XCTAssertEqual(all.rows.filter(\.isChanged).map(\.name), ["rax"])

        let gpr = RegistersPanelModel.make(registers: sampleX86Registers, changedNames: [], architecture: .x86_64, filter: .general)
        XCTAssertEqual(gpr.rows.map(\.name), ["rax", "rbx"])
        // Flag bar is derived from all registers, independent of the active filter.
        XCTAssertNotNil(gpr.flagBar)
    }

    func testRegistersPanelModelFollowAddress() {
        let model = RegistersPanelModel.make(registers: sampleX86Registers, changedNames: [], architecture: .x86_64, filter: nil)
        let byName = Dictionary(uniqueKeysWithValues: model.rows.map { ($0.name, $0) })
        XCTAssertEqual(byName["rax"]?.followAddress, Address(0x7fff5fbff8a0))
        XCTAssertNil(byName["rbx"]?.followAddress)   // 0xfff < 0x1000
        XCTAssertNil(byName["xmm0"]?.followAddress)  // non-numeric
    }

    func testRegistersPanelModelFlagBar() {
        let none = RegistersPanelModel.make(
            registers: [RegisterValue(number: 0, name: "rax", rawHex: "0x1")],
            changedNames: [], architecture: .x86_64, filter: nil)
        XCTAssertNil(none.flagBar)

        let x86 = RegistersPanelModel.make(registers: sampleX86Registers, changedNames: [], architecture: .x86_64, filter: nil)
        XCTAssertEqual(x86.flagBar?.registerName, "rflags")
        XCTAssertEqual(x86.flagBar?.bits.count, 9)
        XCTAssertNil(x86.flagBar?.exceptionLevel)

        let arm = RegistersPanelModel.make(
            registers: [RegisterValue(number: 0, name: "cpsr", rawHex: "0x60000005", group: .flags)],
            changedNames: [], architecture: .aarch64, filter: nil)
        XCTAssertEqual(arm.flagBar?.bits.count, 8)
        XCTAssertEqual(arm.flagBar?.exceptionLevel, "EL1h")
    }

    func testRegistersPanelModelDisplayValueUsesPointerWidth() {
        let regs = [RegisterValue(number: 0, name: "eax", rawHex: "0x10")]
        let x64 = RegistersPanelModel.make(registers: regs, changedNames: [], architecture: .x86_64, filter: nil)
        let x32 = RegistersPanelModel.make(registers: regs, changedNames: [], architecture: .x86_32, filter: nil)
        XCTAssertEqual(x64.rows.first?.displayValue, Address(0x10).formattedHex(width: TargetArchitecture.x86_64.pointerWidthBytes * 2))
        XCTAssertEqual(x32.rows.first?.displayValue, Address(0x10).formattedHex(width: TargetArchitecture.x86_32.pointerWidthBytes * 2))
        XCTAssertNotEqual(x64.rows.first?.displayValue, x32.rows.first?.displayValue)
    }
}
