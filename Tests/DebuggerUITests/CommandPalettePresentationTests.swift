import XCTest
import DebuggerCore
@testable import DebuggerUI

final class CommandPalettePresentationTests: XCTestCase {
    func testBlankQueryReturnsBaseListInOrder() {
        XCTAssertEqual(CommandPaletteModel.commands(query: "  "), CommandPaletteModel.baseCommands)
        XCTAssertEqual(CommandPaletteModel.baseCommands.first, .perspective(.sourceFirst))
        XCTAssertEqual(CommandPaletteModel.baseCommands.last, .connect)
    }

    func testHexQueryAddsAddressCommandsFirst() {
        let commands = CommandPaletteModel.commands(query: "0x1000")
        XCTAssertEqual(Array(commands.prefix(2)), [.jumpDisassembly(Address(0x1000)), .inspectHex(Address(0x1000))])
        XCTAssertEqual(commands[0].title, "Jump Disassembly to \(Address(0x1000).shortHex)")
    }

    func testFiltersOnTitleAndSubtitle() {
        XCTAssertEqual(CommandPaletteModel.commands(query: "qemu"), [.monitorInfoMem, .monitorSystemReset])
        XCTAssertEqual(CommandPaletteModel.commands(query: "OPCODES"), [.toggleBytesColumn])   // subtitle match
        XCTAssertTrue(CommandPaletteModel.commands(query: "no such command").isEmpty)
    }

    func testEveryCommandHasText() {
        for command in CommandPaletteModel.baseCommands + [.jumpDisassembly(Address(1)), .inspectHex(Address(1))] {
            XCTAssertFalse(command.title.isEmpty)
            XCTAssertFalse(command.subtitle.isEmpty)
        }
    }
}
