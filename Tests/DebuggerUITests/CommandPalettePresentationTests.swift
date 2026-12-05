import XCTest
import DebuggerCore
@testable import DebuggerUI

final class CommandPalettePresentationTests: XCTestCase {
    private let perspectives = PerspectiveRegistry.standard.choices
    private var base: [PaletteCommand] { CommandPaletteModel.baseCommands(perspectives: perspectives) }

    private func commands(_ query: String) -> [PaletteCommand] {
        CommandPaletteModel.commands(query: query, perspectives: perspectives)
    }

    func testBlankQueryReturnsBaseListInOrder() {
        XCTAssertEqual(commands("  "), base)
        XCTAssertEqual(base.first, .perspective(perspectives[0]))
        XCTAssertEqual(base.last, .connect)
    }

    func testPerspectiveCommandsComeFromTheRegistry() {
        XCTAssertEqual(Array(base.prefix(3)).map(\.title), [
            "Switch to Source Perspective (⌘1)",
            "Switch to Hybrid Perspective (⌘2)",
            "Switch to Low-Level Perspective (⌘3)",
        ])
        XCTAssertEqual(base[2].subtitle, "Classic OllyDbg/x64dbg 4-pane layout")
        let tenth = PerspectiveChoice(id: "x", title: "Extra", menuTitle: "Extra", subtitle: "s", shortcut: nil)
        XCTAssertEqual(PaletteCommand.perspective(tenth).title, "Switch to Extra Perspective")
    }

    func testHexQueryAddsAddressCommandsFirst() {
        let list = commands("0x1000")
        XCTAssertEqual(Array(list.prefix(2)), [.jumpDisassembly(Address(0x1000)), .inspectHex(Address(0x1000))])
        XCTAssertEqual(list[0].title, "Jump Disassembly to \(Address(0x1000).shortHex)")
    }

    func testFiltersOnTitleAndSubtitle() {
        XCTAssertEqual(commands("qemu"), [.monitorInfoMem, .monitorSystemReset])
        XCTAssertEqual(commands("OPCODES"), [.toggleBytesColumn])   // subtitle match
        XCTAssertTrue(commands("no such command").isEmpty)
    }

    func testEveryCommandHasText() {
        for command in base + [.jumpDisassembly(Address(1)), .inspectHex(Address(1))] {
            XCTAssertFalse(command.title.isEmpty)
            XCTAssertFalse(command.subtitle.isEmpty)
        }
    }
}
