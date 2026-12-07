import XCTest
import DebuggerCore
@testable import DebuggerUI

final class DisassemblyViewModelTests: XCTestCase {
    private func ins(
        _ addr: UInt64, _ text: String = "nop", fn: String? = nil, offset: Int? = nil,
        line: Int? = nil, comment: String? = nil
    ) -> DisassemblyItem {
        DisassemblyItem(instruction: DisassemblyInstruction(
            address: Address(addr), opcodes: "90", fullText: text, functionName: fn, functionOffset: offset,
            sourceFile: line == nil ? nil : "a.c", sourceLine: line, comment: comment))
    }

    private func make(
        _ items: [DisassemblyItem],
        arrows: [BranchArrow] = [],
        pc: UInt64? = nil,
        selected: UInt64? = nil,
        sourceLine: Int? = nil,
        token: String? = nil,
        breakpoints: [Breakpoint] = [],
        registers: [RegisterValue] = [],
        columns: Set<DisassemblyColumn> = DisassemblyColumn.defaultVisible,
        architecture: TargetArchitecture = .x86_64,
        capabilities: BackendCapabilities = []
    ) -> DisassemblyViewModel {
        DisassemblyViewModel.make(
            items: items, branchArrows: arrows, activePC: pc.map(Address.init), selectedAddress: selected.map(Address.init),
            highlightedSourceLine: sourceLine, highlightedToken: token, breakpoints: breakpoints, registers: registers,
            visibleColumns: columns, architecture: architecture, syntax: .intel, capabilities: capabilities)
    }

    private func row(_ model: DisassemblyViewModel, _ index: Int) -> DisassemblyInstructionRowViewModel {
        guard let row = model.rows[index].instruction else {
            XCTFail("row \(index) is not an instruction")
            fatalError()
        }
        return row
    }

    // MARK: - Rows

    func testRowsKeepOrderAndIDsAndFormatSourceHeaders() {
        let items = [DisassemblyItem(sourceFile: "/src/a.c", line: 7, text: "  x = 1;"), ins(0x10)]
        let model = make(items)
        XCTAssertEqual(model.rows.map(\.id), items.map(\.id))
        XCTAssertEqual(model.rows[0].content, .sourceHeader("  a.c:7  x = 1;"))
        XCTAssertNil(model.rows[0].instruction)
        XCTAssertNotNil(model.rows[1].instruction)
    }

    func testInstructionText() {
        let model = make([ins(0x1000, "mov rax, 0x10")], architecture: .x86_32)
        let r = row(model, 0)
        XCTAssertEqual(r.addressText, Address(0x1000).formattedHex(width: TargetArchitecture.x86_32.hexAddressWidth, prefix: false))
        XCTAssertEqual(model.addressWidth, TargetArchitecture.x86_32.hexAddressWidth)
        XCTAssertEqual(r.opcodes, "90")
        XCTAssertEqual(r.mnemonic, "mov")
        XCTAssertEqual(r.mnemonicStyle, .other)
        XCTAssertEqual(r.operandsText, "rax, 0x10")
        XCTAssertEqual(r.operands.map(\.style), [.identifier, .punctuation, .punctuation, .immediate])
    }

    func testRowStateFlagsAndScrollRows() {
        let items = [DisassemblyItem(sourceFile: "a.c", line: 1), ins(0x10, line: 3), ins(0x14), ins(0x18)]
        let model = make(items, pc: 0x14, selected: 0x18, sourceLine: 3,
                         breakpoints: [Breakpoint(id: "1", kind: .software, address: Address(0x10), originalLocation: "*0x10")])
        XCTAssertEqual(model.activeRow, 2)
        XCTAssertEqual(model.selectedRow, 3)
        XCTAssertTrue(row(model, 1).matchesHighlightedSourceLine)
        XCTAssertTrue(row(model, 1).hasBreakpoint)
        XCTAssertTrue(row(model, 2).isActive)
        XCTAssertFalse(row(model, 2).hasBreakpoint)
        XCTAssertTrue(row(model, 3).isSelected)
        XCTAssertNil(make(items).activeRow)
    }

    func testFunctionSeparatorAndTrailingText() {
        let model = make([
            ins(0x10, fn: "main", offset: 0),
            ins(0x14, fn: "main", offset: 4, comment: "loop"),
            ins(0x18, fn: "helper", offset: 0),
            ins(0x1c)
        ])
        XCTAssertFalse(row(model, 1).startsNewFunction)
        XCTAssertTrue(row(model, 2).startsNewFunction)
        XCTAssertEqual(row(model, 0).trailing, .symbol("<main>"))
        XCTAssertEqual(row(model, 1).trailing, .comment("; loop"))
        XCTAssertNil(row(model, 3).trailing)
    }

    // MARK: - Tokens & tooltips

    func testOperandTokensCarryHighlightTooltipAndClickAction() {
        let rax = RegisterValue(number: 0, name: "rax", rawHex: "0x2a")
        let model = make([ins(0x10, "mov eax, 0x1")], token: "EAX", registers: [rax])
        let tokens = row(model, 0).operands
        XCTAssertEqual(tokens.map(\.text), ["eax", ",", " ", "0x1"])
        XCTAssertEqual(tokens[0].isHighlighted, true)
        XCTAssertEqual(tokens[0].tooltip, DisassemblyTooltip.register(token: "eax", register: rax, pointerWidthBytes: 8))
        XCTAssertEqual(tokens[0].clickAction, .highlightToken(nil))        // clicking the highlighted token clears it
        XCTAssertEqual(tokens[3].clickAction, .highlightToken("0x1"))
        XCTAssertNil(tokens[3].tooltip)
        XCTAssertNil(tokens[1].clickAction)                                 // punctuation does nothing
    }

    func testDocumentationTextAndTooltip() throws {
        let model = make([ins(0x10, "ret")], architecture: .aarch64)
        let doc = try XCTUnwrap(InstructionDocumentationProvider.lookup(
            instruction: DisassemblyInstruction(address: Address(0x10), opcodes: "90", fullText: "ret"),
            architecture: .aarch64, syntax: .intel))
        let r = row(model, 0)
        XCTAssertEqual(r.mnemonicStyle, .return)
        XCTAssertEqual(r.documentation, DisassemblyDocumentationText(syntax: doc.syntax, summary: doc.summary))
        XCTAssertEqual(r.mnemonicTooltip, DisassemblyTooltip.documentation(doc))
    }

    // MARK: - Actions & menu

    func testRowActionsAndMenu() {
        let arrow = BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(0x40), sourceRow: 0, targetRow: nil,
                                lane: 0, kind: .unconditional, evaluation: .unknown)
        let model = make([ins(0x10, "jmp 0x40"), ins(0x14)], arrows: [arrow],
                         breakpoints: [Breakpoint(id: "1", kind: .software, address: Address(0x10), originalLocation: "*0x10")])
        let r = row(model, 0)
        XCTAssertEqual(r.selectAction, .select(Address(0x10)))
        XCTAssertEqual(r.breakpointAction, .toggleBreakpoint(Address(0x10)))
        XCTAssertEqual(r.followAction, .followAddress(Address(0x40)))
        XCTAssertNil(row(model, 1).followAction)

        let addr = Address(0x10).shortHex
        XCTAssertEqual(r.menu, [
            .item(title: "Remove Breakpoint (\(addr))", action: .toggleBreakpoint(Address(0x10))),
            .item(title: "Run to Cursor", action: .runToAddress(Address(0x10))),
            .separator,
            .item(title: "Follow Target (\(Address(0x40).shortHex))", action: .followAddress(Address(0x40))),
            .item(title: "Inspect in Hex Dump (\(addr))", action: .followInHex(Address(0x10))),
            .separator,
            .item(title: "Copy Address", action: .copyToPasteboard(addr)),
            .item(title: "Copy Instruction", action: .copyToPasteboard("\(addr)  jmp 0x40"))
        ])
    }

    func testMenuOffersSetPCOnlyWithCapability() {
        let title = "Set Program Counter Here"
        func titles(_ caps: BackendCapabilities) -> [String] {
            row(make([ins(0x10)], capabilities: caps), 0).menu.compactMap {
                if case .item(let t, _) = $0 { return t }
                return nil
            }
        }
        XCTAssertFalse(titles([]).contains(title))
        XCTAssertTrue(titles([.setNextStatement]).contains(title))
        XCTAssertTrue(titles([]).first!.hasPrefix("Add Breakpoint"))
    }

    func testColumnMenuFollowsVisibleColumns() {
        let model = make([], columns: [.mnemonic])
        XCTAssertEqual(model.visibleColumns, [.mnemonic])
        XCTAssertEqual(model.columnMenu, DisassemblyColumnMenuItem.items(visibleColumns: [.mnemonic]))
    }

    // MARK: - Branches

    func testBranchBadge() {
        let taken = BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(0x18), sourceRow: 0, targetRow: 2,
                                lane: 0, kind: .conditional, evaluation: .taken)
        let model = make([ins(0x10, "je 0x18"), ins(0x14), ins(0x18)], arrows: [taken])
        XCTAssertEqual(row(model, 0).branchBadge, DisassemblyBranchBadge(text: "✓ TAKEN", isTaken: true))
        XCTAssertNil(row(model, 1).branchBadge)
    }

    func testArrowGeometryAndRoles() {
        let items = [ins(0x10), ins(0x14), ins(0x18), ins(0x1c)]
        let forward = BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(0x18), sourceRow: 0, targetRow: 2,
                                  lane: 1, kind: .conditional, evaluation: .notTaken)
        let backwardOut = BranchArrow(sourceAddress: Address(0x18), targetAddress: Address(0x4), sourceRow: 2, targetRow: nil,
                                      lane: 0, kind: .unconditional, evaluation: .unknown)
        let callOut = BranchArrow(sourceAddress: Address(0x1c), targetAddress: Address(0x900), sourceRow: 3, targetRow: nil,
                                  lane: 0, kind: .call, evaluation: .unknown)

        let idle = make(items, arrows: [forward, backwardOut, callOut])
        XCTAssertEqual(idle.arrows.map(\.id), [forward.id, backwardOut.id, callOut.id])

        let f = idle.arrows[0]
        XCTAssertEqual([f.sourceRow, f.endRow, f.lane], [0, 2, 1])
        XCTAssertEqual(f.role, .forward)                 // not-taken only shows while active
        XCTAssertTrue(f.isDashed)
        XCTAssertTrue(f.hasArrowhead)
        XCTAssertFalse(f.isActive)

        let b = idle.arrows[1]
        XCTAssertEqual(b.role, .backward)
        XCTAssertEqual(b.endRow, 0)                      // off-listing backward target clamps to the first row
        XCTAssertFalse(b.hasArrowhead)
        XCTAssertFalse(b.isOffListingStub)

        let c = idle.arrows[2]
        XCTAssertEqual(c.role, .call)
        XCTAssertTrue(c.isOffListingStub)
        XCTAssertFalse(c.pointsUp)

        let active = make(items, arrows: [forward], pc: 0x10).arrows[0]
        XCTAssertTrue(active.isActive)
        XCTAssertEqual(active.role, .notTaken)
        XCTAssertFalse(active.isDashed)
        XCTAssertTrue(make(items, arrows: [forward], selected: 0x10).arrows[0].isActive)
    }

    func testForwardOffListingTargetClampsToLastRow() {
        let arrow = BranchArrow(sourceAddress: Address(0x10), targetAddress: Address(0x99), sourceRow: 0, targetRow: nil,
                                lane: 0, kind: .unconditional, evaluation: .unknown)
        XCTAssertEqual(make([ins(0x10), ins(0x14), ins(0x18)], arrows: [arrow]).arrows[0].endRow, 2)
    }

    // MARK: - Store routing

    @MainActor
    func testSelectActionSelectsAddressAndHighlightsSourceLine() {
        let store = DebugStore(registry: BackendRegistry(), defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        store.disassembly.items = [ins(0x10, line: 12), ins(0x14)]

        store.handle(DisassemblyAction.select(Address(0x10)))
        XCTAssertEqual(store.disassembly.selectedAddress, Address(0x10))
        XCTAssertEqual(store.source.highlightedLine, 12)

        store.handle(DisassemblyAction.select(Address(0x14)))           // no line info: keeps the last highlight
        XCTAssertEqual(store.disassembly.selectedAddress, Address(0x14))
        XCTAssertEqual(store.source.highlightedLine, 12)
    }

    func testEmptyListing() {
        let model = make([])
        XCTAssertTrue(model.rows.isEmpty)
        XCTAssertTrue(model.arrows.isEmpty)
        XCTAssertNil(model.activeRow)
        XCTAssertEqual(DisassemblyViewModel.empty.rows, [])
    }
}
