import XCTest
import DebuggerCore
@testable import DebuggerUI

final class DisassemblyPanePresentationTests: XCTestCase {
    private func item(_ addr: UInt64, fn: String?) -> DisassemblyItem {
        DisassemblyItem(instruction: DisassemblyInstruction(address: Address(addr), opcodes: "90", fullText: "nop", functionName: fn))
    }
    private let frames = [StackFrame(level: 0, address: Address(0x9000), functionName: "frame_fn")]

    func testActiveFunctionPrefersInstructionAtPC() {
        let items = [item(0x1000, fn: "other"), item(0x1004, fn: "kmain")]
        XCTAssertEqual(DisassemblyPaneModel.activeFunctionName(pc: Address(0x1004), items: items, frames: frames), "kmain")
    }

    func testActiveFunctionFallsBackToTopFrame() {
        let items = [item(0x1000, fn: nil), item(0x1004, fn: "")]
        XCTAssertEqual(DisassemblyPaneModel.activeFunctionName(pc: Address(0x1004), items: items, frames: frames), "frame_fn")
        XCTAssertEqual(DisassemblyPaneModel.activeFunctionName(pc: nil, items: items, frames: frames), "frame_fn")
        XCTAssertNil(DisassemblyPaneModel.activeFunctionName(pc: nil, items: [], frames: []))
    }

    func testUnknownFunctionIsHidden() {
        XCTAssertNil(DisassemblyPaneModel.activeFunctionName(pc: Address(0x1000), items: [item(0x1000, fn: "??")], frames: frames))
        let unknownFrame = [StackFrame(level: 0, address: Address(0x9000), functionName: "??")]
        XCTAssertNil(DisassemblyPaneModel.activeFunctionName(pc: nil, items: [], frames: unknownFrame))
    }

    func testSyntaxPickerOnlyOnX86() {
        XCTAssertTrue(DisassemblyPaneModel.showsSyntaxPicker(for: .x86_64))
        XCTAssertTrue(DisassemblyPaneModel.showsSyntaxPicker(for: .x86_32))
        XCTAssertTrue(DisassemblyPaneModel.showsSyntaxPicker(for: .x86_16))
        XCTAssertFalse(DisassemblyPaneModel.showsSyntaxPicker(for: .aarch64))
        XCTAssertFalse(DisassemblyPaneModel.showsSyntaxPicker(for: .riscv64))
    }

    func testMakeColumnItemsKeepLastColumn() {
        let only: Set<DisassemblyColumn> = [.mnemonic]
        let model = DisassemblyPaneModel.make(pc: nil, items: [], frames: [], includeRelated: false, architecture: .aarch64,
                                              syntax: .intel, mode: .assemblyOnly, visibleColumns: only)
        XCTAssertEqual(model.columnItems.count, DisassemblyColumn.allCases.count)
        let mnemonic = model.columnItems.first { $0.column == .mnemonic }
        XCTAssertEqual(mnemonic?.isVisible, true)
        XCTAssertEqual(mnemonic?.isEnabled, false)
        XCTAssertFalse(model.showsSyntaxPicker)
        XCTAssertNil(model.pc)
        XCTAssertNil(model.section)
    }

    func testSectionBadgeShowsNameAndRange() {
        func make(_ section: DisassemblySection?) -> DisassemblyPaneModel {
            DisassemblyPaneModel.make(pc: nil, items: [], frames: [], section: section, includeRelated: true,
                                      architecture: .x86_64, syntax: .intel, mode: .assemblyOnly,
                                      visibleColumns: DisassemblyColumn.defaultVisible)
        }
        let text = DisassemblySection(name: ".text", start: Address(0x1000), end: Address(0x2000))
        XCTAssertEqual(make(text).section?.name, ".text")
        XCTAssertEqual(make(text).section?.rangeText, text.rangeText)
        XCTAssertEqual(make(DisassemblySection(name: "", start: Address(0x1000), end: Address(0x2000))).section?.name, "Section")
        XCTAssertNil(make(nil).section)
    }
}
