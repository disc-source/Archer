import XCTest
import DebuggerCore
@testable import DebuggerUI

final class DisassemblyCanvasPresentationTests: XCTestCase {
    private func ins(_ addr: UInt64, _ text: String = "nop", fn: String? = nil, offset: Int? = nil) -> DisassemblyInstruction {
        DisassemblyInstruction(address: Address(addr), opcodes: "90", fullText: text, functionName: fn, functionOffset: offset)
    }

    private func item(_ i: DisassemblyInstruction) -> DisassemblyItem { DisassemblyItem(instruction: i) }

    // MARK: - Model

    func testMakeDerivesBreakpointsWidthAndCapabilities() {
        let model = DisassemblyCanvasModel.make(
            items: [], branchArrows: [], activePC: nil, selectedAddress: nil, highlightedSourceLine: nil,
            highlightedToken: nil,
            breakpoints: [
                Breakpoint(id: "1", kind: .hardware, address: Address(0x1000), originalLocation: "*0x1000"),
                Breakpoint(id: "2", kind: .software, location: SourceLocation(file: "a.c", line: 1), originalLocation: "a.c:1")
            ],
            registers: [], visibleColumns: [.address], architecture: .x86_32, syntax: .att, capabilities: [])
        XCTAssertEqual(model.breakpointAddresses, [Address(0x1000)])
        XCTAssertEqual(model.addressWidth, TargetArchitecture.x86_32.hexAddressWidth)
        XCTAssertFalse(model.canSetProgramCounter)
        XCTAssertTrue(model.canRunToCursor)
        XCTAssertTrue(model.canFollowInHex)

        let withSetPC = DisassemblyCanvasModel.make(
            items: [], branchArrows: [], activePC: nil, selectedAddress: nil, highlightedSourceLine: nil,
            highlightedToken: nil, breakpoints: [], registers: [], visibleColumns: [], architecture: .aarch64,
            syntax: .intel, capabilities: [.setNextStatement])
        XCTAssertTrue(withSetPC.canSetProgramCounter)
    }

    func testRowOfInstructionSkipsSourceHeaders() {
        let items = [DisassemblyItem(sourceFile: "a.c", line: 1), item(ins(0x10)), item(ins(0x14))]
        XCTAssertEqual(DisassemblyCanvasModel.row(ofInstructionAt: Address(0x14), in: items), 2)
        XCTAssertNil(DisassemblyCanvasModel.row(ofInstructionAt: Address(0x99), in: items))
    }

    func testRowHitTesting() {
        XCTAssertEqual(DisassemblyCanvasLayout.row(atY: 39.9, rowHeight: 20, rowCount: 2), 1)
        XCTAssertNil(DisassemblyCanvasLayout.row(atY: 40, rowHeight: 20, rowCount: 2))
        XCTAssertNil(DisassemblyCanvasLayout.row(atY: -21, rowHeight: 20, rowCount: 2))
    }

    // MARK: - Registers & tooltips

    func testRegisterResolverAliases() {
        let resolver = DisassemblyRegisterResolver(registers: [
            RegisterValue(number: 0, name: "X5", rawHex: "0x5"),
            RegisterValue(number: 1, name: "x29", rawHex: "0x29"),
            RegisterValue(number: 2, name: "x30", rawHex: "0x30"),
            RegisterValue(number: 3, name: "rax", rawHex: "0xa")
        ])
        XCTAssertEqual(resolver.register(forToken: "x5")?.name, "X5")      // case-insensitive
        XCTAssertEqual(resolver.register(forToken: "w5")?.name, "X5")      // wN -> xN
        XCTAssertEqual(resolver.register(forToken: "fp")?.name, "x29")
        XCTAssertEqual(resolver.register(forToken: "LR")?.name, "x30")
        XCTAssertEqual(resolver.register(forToken: "%eax")?.name, "rax")   // AT&T prefix + 32-bit alias
        XCTAssertEqual(resolver.register(forToken: "$rax")?.name, "rax")
        XCTAssertNil(resolver.register(forToken: "w31"))
        XCTAssertNil(resolver.register(forToken: "0x10"))
    }

    func testTooltips() {
        let reg = RegisterValue(number: 0, name: "rax", rawHex: "0xffffffffffffffff", annotation: "minus one")
        XCTAssertEqual(
            DisassemblyTooltip.register(token: "eax", register: reg, pointerWidthBytes: 8),
            "eax (rax) = \(reg.formattedValue(pointerWidthBytes: 8))\ndec: 18446744073709551615  (signed: -1)\nminus one"
        )
        let doc = InstructionDocumentation(mnemonic: "mov", syntax: "mov dst, src", summary: "Copy", details: "Moves data.")
        XCTAssertEqual(DisassemblyTooltip.documentation(doc), "mov — Copy\nSyntax: mov dst, src\nMoves data.")
        XCTAssertEqual(DisassemblyTooltip.documentation(InstructionDocumentation(mnemonic: "nop", syntax: "nop", summary: "No-op")),
                       "nop — No-op\nSyntax: nop")
    }

    // MARK: - Token & mnemonic classification

    func testOperandTokenKinds() {
        XCTAssertEqual(OperandTokenKind("0x10"), .immediate)
        XCTAssertEqual(OperandTokenKind("#4"), .immediate)
        XCTAssertEqual(OperandTokenKind("$0x8"), .immediate)
        XCTAssertEqual(OperandTokenKind(","), .punctuation)
        XCTAssertEqual(OperandTokenKind("x0"), .identifier)
        XCTAssertEqual(OperandTokenKind("7"), .identifier)   // single digit is not punctuation
    }

    func testMnemonicKinds() {
        XCTAssertEqual(MnemonicKind("RET"), .return)
        XCTAssertEqual(MnemonicKind("bl"), .call)
        XCTAssertEqual(MnemonicKind("jne"), .branch)
        XCTAssertEqual(MnemonicKind("b.eq"), .branch)
        XCTAssertEqual(MnemonicKind("cbz"), .branch)
        XCTAssertEqual(MnemonicKind("cmp"), .compare)
        XCTAssertEqual(MnemonicKind("msr"), .system)
        XCTAssertEqual(MnemonicKind("add"), .other)
    }

    func testTokenHighlightToggle() {
        XCTAssertEqual(DisassemblyTokenHighlight.toggled(clicked: "x0", current: nil), "x0")
        XCTAssertNil(DisassemblyTokenHighlight.toggled(clicked: "X0", current: "x0"))
        XCTAssertEqual(DisassemblyTokenHighlight.toggled(clicked: "x1", current: "x0"), "x1")
        XCTAssertEqual(DisassemblyTokenHighlight.toggled(clicked: ",", current: "x0"), "x0")
    }

    // MARK: - Row text

    func testRowText() {
        XCTAssertEqual(DisassemblyRowText.sourceHeader(file: "/src/kernel/main.c", line: 42, text: "  x = 1; "),
                       "  main.c:42  x = 1;")
        XCTAssertEqual(DisassemblyRowText.symbol(function: "kmain", offset: nil), "<kmain>")
        XCTAssertEqual(DisassemblyRowText.symbol(function: "kmain", offset: 0), "<kmain>")
        XCTAssertEqual(DisassemblyRowText.symbol(function: "kmain", offset: 28), "<kmain+0x1c>")
    }

    func testBranchBadge() {
        let arrows = [
            BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(0x40), sourceRow: 0, targetRow: 3, lane: 0, kind: .conditional, evaluation: .taken),
            BranchArrow(sourceAddress: Address(0x14), targetAddress: Address(0x40), sourceRow: 1, targetRow: 3, lane: 0, kind: .conditional, evaluation: .notTaken),
            BranchArrow(sourceAddress: Address(0x18), targetAddress: Address(0x80), sourceRow: 2, targetRow: nil, lane: 0, kind: .call, evaluation: .taken),
            BranchArrow(sourceAddress: Address(0x1c), targetAddress: Address(0x40), sourceRow: 2, targetRow: 3, lane: 0, kind: .conditional, evaluation: .unknown)
        ]
        XCTAssertEqual(DisassemblyRowText.branchBadge(for: Address(0x10), arrows: arrows)?.text, "✓ TAKEN")
        XCTAssertEqual(DisassemblyRowText.branchBadge(for: Address(0x14), arrows: arrows)?.isTaken, false)
        XCTAssertNil(DisassemblyRowText.branchBadge(for: Address(0x18), arrows: arrows))   // calls get no badge
        XCTAssertNil(DisassemblyRowText.branchBadge(for: Address(0x1c), arrows: arrows))   // unevaluated
    }

    func testStartsNewFunction() {
        let items = [
            item(ins(0x10, fn: "a")),
            item(ins(0x14, fn: "a")),
            DisassemblyItem(sourceFile: "b.c", line: 1),
            item(ins(0x20, fn: "b")),
            item(ins(0x24, fn: nil))
        ]
        XCTAssertFalse(DisassemblyRowText.startsNewFunction(at: 0, in: items))
        XCTAssertFalse(DisassemblyRowText.startsNewFunction(at: 1, in: items))
        XCTAssertTrue(DisassemblyRowText.startsNewFunction(at: 3, in: items))   // looks past the source header
        XCTAssertFalse(DisassemblyRowText.startsNewFunction(at: 4, in: items))  // no function name
    }

    // MARK: - Menus

    func testContextMenuModel() {
        let i = ins(0x10, "b 0x40")
        let model = DisassemblyCanvasModel(
            items: [item(i)],
            branchArrows: [BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(0x40), sourceRow: 0, targetRow: nil, lane: 0, kind: .unconditional, evaluation: .unknown)],
            breakpointAddresses: [Address(0x10)],
            canSetProgramCounter: true, canFollowInHex: false)
        let menu = DisassemblyContextMenuModel(instruction: i, model: model)
        XCTAssertEqual(menu.breakpointTitle, "Remove Breakpoint (\(Address(0x10).shortHex))")
        XCTAssertTrue(menu.showsRunToCursor)
        XCTAssertTrue(menu.showsSetProgramCounter)
        XCTAssertEqual(menu.followTarget, Address(0x40))
        XCTAssertEqual(menu.followTitle, "Follow Target (\(Address(0x40).shortHex))")
        XCTAssertNil(menu.hexTitle)

        let plain = DisassemblyContextMenuModel(instruction: ins(0x20), model: DisassemblyCanvasModel(items: []))
        XCTAssertEqual(plain.breakpointTitle, "Add Breakpoint (\(Address(0x20).shortHex))")
        XCTAssertNil(plain.followTitle)
        XCTAssertFalse(plain.showsSetProgramCounter)
        XCTAssertEqual(plain.hexTitle, "Inspect in Hex Dump (\(Address(0x20).shortHex))")
    }

    func testColumnMenuKeepsLastVisibleColumn() {
        let single = DisassemblyColumnMenuItem.items(visibleColumns: [.mnemonic])
        XCTAssertEqual(single.map(\.column), DisassemblyColumn.allCases)
        XCTAssertEqual(single.first { $0.column == .mnemonic }, DisassemblyColumnMenuItem(column: .mnemonic, isVisible: true, isEnabled: false))
        XCTAssertEqual(single.first { $0.column == .address }, DisassemblyColumnMenuItem(column: .address, isVisible: false, isEnabled: true))

        XCTAssertTrue(DisassemblyColumnMenuItem.items(visibleColumns: [.mnemonic, .address]).allSatisfy(\.isEnabled))
    }

    // MARK: - Column layout

    func testColumnLayoutClampingAndFrames() {
        let layout = DisassemblyColumnLayout()
        layout.setCustomWidth(5, for: .mnemonic)
        XCTAssertEqual(layout.width(for: .mnemonic), DisassemblyColumn.mnemonic.minWidth)
        layout.setCustomWidth(10_000, for: .mnemonic)
        XCTAssertEqual(layout.width(for: .mnemonic), DisassemblyColumn.mnemonic.maxWidth)

        layout.setCustomWidth(100, for: .address)
        layout.setCustomWidth(120, for: .mnemonic)
        let frames = layout.columnFrames(visibleColumns: [.mnemonic, .address])
        XCTAssertEqual(frames.map(\.column), DisassemblyColumn.orderedVisible(from: [.mnemonic, .address]))
        XCTAssertEqual(frames.first?.minX, 0)
        XCTAssertEqual(frames.last?.minX, frames.first?.maxX)
        XCTAssertEqual(layout.totalWidth(visibleColumns: [.mnemonic, .address]), 220)

        layout.resetAllWidths()
        XCTAssertNotEqual(layout.width(for: .address), 100)
    }
}
