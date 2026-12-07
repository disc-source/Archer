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
        XCTAssertEqual(DisassemblyHeaderViewModel.activeFunctionName(pc: Address(0x1004), items: items, frames: frames), "kmain")
    }

    func testActiveFunctionFallsBackToTopFrame() {
        let items = [item(0x1000, fn: nil), item(0x1004, fn: "")]
        XCTAssertEqual(DisassemblyHeaderViewModel.activeFunctionName(pc: Address(0x1004), items: items, frames: frames), "frame_fn")
        XCTAssertEqual(DisassemblyHeaderViewModel.activeFunctionName(pc: nil, items: items, frames: frames), "frame_fn")
        XCTAssertNil(DisassemblyHeaderViewModel.activeFunctionName(pc: nil, items: [], frames: []))
    }

    func testUnknownFunctionIsHidden() {
        XCTAssertNil(DisassemblyHeaderViewModel.activeFunctionName(pc: Address(0x1000), items: [item(0x1000, fn: "??")], frames: frames))
        let unknownFrame = [StackFrame(level: 0, address: Address(0x9000), functionName: "??")]
        XCTAssertNil(DisassemblyHeaderViewModel.activeFunctionName(pc: nil, items: [], frames: unknownFrame))
    }

    func testSyntaxPickerOnlyOnX86() {
        XCTAssertTrue(DisassemblyHeaderViewModel.showsSyntaxPicker(for: .x86_64))
        XCTAssertTrue(DisassemblyHeaderViewModel.showsSyntaxPicker(for: .x86_32))
        XCTAssertTrue(DisassemblyHeaderViewModel.showsSyntaxPicker(for: .x86_16))
        XCTAssertFalse(DisassemblyHeaderViewModel.showsSyntaxPicker(for: .aarch64))
        XCTAssertFalse(DisassemblyHeaderViewModel.showsSyntaxPicker(for: .riscv64))
    }

    func testMakeColumnItemsKeepLastColumn() {
        let only: Set<DisassemblyColumn> = [.mnemonic]
        let model = DisassemblyHeaderViewModel.make(pc: nil, items: [], frames: [], includeRelated: false, architecture: .aarch64,
                                              syntax: .intel, mode: .assemblyOnly, visibleColumns: only)
        XCTAssertEqual(model.columnItems.count, DisassemblyColumn.allCases.count)
        let mnemonic = model.columnItems.first { $0.column == .mnemonic }
        XCTAssertEqual(mnemonic?.isVisible, true)
        XCTAssertEqual(mnemonic?.isEnabled, false)
        XCTAssertNil(model.syntaxPicker)
        XCTAssertNil(model.jumpToPC)
        XCTAssertNil(model.section)
    }

    func testSectionBadgeShowsNameAndRange() {
        func make(_ section: DisassemblySection?) -> DisassemblyHeaderViewModel {
            DisassemblyHeaderViewModel.make(pc: nil, items: [], frames: [], section: section, includeRelated: true,
                                      architecture: .x86_64, syntax: .intel, mode: .assemblyOnly,
                                      visibleColumns: DisassemblyColumn.defaultVisible)
        }
        let text = DisassemblySection(name: ".text", start: Address(0x1000), end: Address(0x2000))
        XCTAssertEqual(make(text).section?.name, ".text")
        XCTAssertEqual(make(text).section?.rangeText, text.rangeText)
        XCTAssertEqual(make(DisassemblySection(name: "", start: Address(0x1000), end: Address(0x2000))).section?.name, "Section")
        XCTAssertEqual(make(text).section?.help, "Disassembling all of .text (\(text.rangeText))")
        XCTAssertNil(make(nil).section)
    }

    func testPickersAndJumpButton() {
        let model = DisassemblyHeaderViewModel.make(pc: Address(0x1000), items: [], frames: [], includeRelated: false,
                                                    architecture: .x86_64, syntax: .att, mode: .mixedSourceAndAssembly,
                                                    visibleColumns: DisassemblyColumn.defaultVisible)
        XCTAssertEqual(model.jumpToPC, .init(help: "Jump back to active Program Counter (\(Address(0x1000).shortHex))",
                                             action: .jumpTo(Address(0x1000))))

        let syntax = model.syntaxPicker
        XCTAssertEqual(syntax?.options.map(\.title), ["Intel", "AT&T"])
        XCTAssertEqual(syntax?.selectedID, DisassemblySyntax.att.rawValue)
        XCTAssertEqual(syntax?.action(for: DisassemblySyntax.intel.rawValue), .setSyntax(.intel))
        XCTAssertNil(syntax?.action(for: "nope"))

        XCTAssertEqual(model.modePicker.options.map(\.action), DisassemblyMode.allCases.map { .setMode($0) })
        XCTAssertEqual(model.modePicker.selectedID, DisassemblyMode.mixedSourceAndAssembly.rawValue)
    }

    func testPaneModelCombinesHeaderAndCanvas() {
        let items = [item(0x1000, fn: "kmain")]
        let pane = DisassemblyPaneViewModel.make(
            items: items, branchArrows: [], frames: frames, section: nil, includeRelated: true,
            activePC: Address(0x1000), selectedAddress: nil, highlightedSourceLine: nil, highlightedToken: nil,
            breakpoints: [], registers: [], visibleColumns: [.mnemonic], architecture: .aarch64, syntax: .intel,
            mode: .assemblyOnly, capabilities: [])
        XCTAssertEqual(pane.header, DisassemblyHeaderViewModel.make(
            pc: Address(0x1000), items: items, frames: frames, includeRelated: true, architecture: .aarch64,
            syntax: .intel, mode: .assemblyOnly, visibleColumns: [.mnemonic]))
        XCTAssertEqual(pane.canvas, DisassemblyViewModel.make(
            items: items, branchArrows: [], activePC: Address(0x1000), selectedAddress: nil, highlightedSourceLine: nil,
            highlightedToken: nil, breakpoints: [], registers: [], visibleColumns: [.mnemonic], architecture: .aarch64,
            syntax: .intel, capabilities: []))
        XCTAssertEqual(pane.header.functionName, "kmain")
        XCTAssertEqual(pane.canvas.activeRow, 0)
    }

    @MainActor
    func testCanvasActionsRouteThroughPaneHandler() {
        let store = DebugStore(registry: BackendRegistry(), defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        store.disassembly.items = [item(0x1000, fn: nil)]
        store.handle(DisassemblyPaneAction.canvas(.select(Address(0x1000))))
        XCTAssertEqual(store.disassembly.selectedAddress, Address(0x1000))
        store.handle(DisassemblyPaneAction.canvas(.highlightToken("x0")))
        XCTAssertEqual(store.disassembly.highlightedToken, "x0")
    }

    @MainActor
    func testSelectingInstructionLoadsItsSourceFileWhenNoneIsOpen() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("archer-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("main.c").path
        try "int a;\nint b;\nint c;".write(toFile: file, atomically: true, encoding: .utf8)

        let store = DebugStore(registry: BackendRegistry(), defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        store.disassembly.items = [DisassemblyItem(instruction: DisassemblyInstruction(
            address: Address(0x1000), opcodes: "90", fullText: "nop", sourceFile: file, sourceLine: 2))]
        XCTAssertNil(store.source.activeFile)

        store.handle(DisassemblyPaneAction.canvas(.select(Address(0x1000))))
        let deadline = Date().addingTimeInterval(2)
        while store.source.activeLines.isEmpty && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
        XCTAssertEqual(store.source.activeFile.map { ($0 as NSString).resolvingSymlinksInPath },
                       (file as NSString).resolvingSymlinksInPath)
        XCTAssertEqual(store.source.activeLines.count, 3)
        XCTAssertEqual(store.source.highlightedLine, 2)
    }

    func testInstructionFileMatchesActiveFile() {
        XCTAssertTrue(DebugStore.isShowing("/src/a.c", activeFile: "/src/a.c"))
        XCTAssertTrue(DebugStore.isShowing("a.c", activeFile: "/src/a.c"))
        XCTAssertFalse(DebugStore.isShowing("/src/b.c", activeFile: "/src/a.c"))
        XCTAssertFalse(DebugStore.isShowing("/src/a.c", activeFile: nil))
    }
}
