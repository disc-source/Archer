import XCTest
import DebuggerCore
@testable import DebuggerUI

final class HexPanePresentationTests: XCTestCase {
    func testHexBytesParser() {
        XCTAssertEqual(HexBytesParser.parse("90 90"), Data([0x90, 0x90]))
        XCTAssertEqual(HexBytesParser.parse("0x90,0X91"), Data([0x90, 0x91]))
        XCTAssertEqual(HexBytesParser.parse("deadBEEF"), Data([0xde, 0xad, 0xbe, 0xef]))
        XCTAssertNil(HexBytesParser.parse("909"))       // odd digit count
        XCTAssertNil(HexBytesParser.parse("zz"))        // not hex
        XCTAssertNil(HexBytesParser.parse("  "))        // empty
    }

    func testNavigationTarget() {
        XCTAssertEqual(HexNavigationTarget.parse("0x1000"), .address(Address(0x1000)))
        XCTAssertEqual(HexNavigationTarget.parse("$sp + 8"), .expression("$sp + 8"))
    }

    func testPatchDraft() {
        XCTAssertEqual(MemoryPatchDraft.defaultAddress(inspectorLabel: "0x2000", base: Address(0x1000)), "0x2000")
        XCTAssertEqual(MemoryPatchDraft.defaultAddress(inspectorLabel: "rax", base: Address(0x1000)), Address(0x1000).shortHex)

        XCTAssertTrue(MemoryPatchDraft(address: "0x1000", bytes: "90").isValid)
        XCTAssertFalse(MemoryPatchDraft(address: "0x1000", bytes: "9").isValid)
        XCTAssertFalse(MemoryPatchDraft(address: "", bytes: "90").isValid)
    }

    func testMakeCapabilities() {
        let none = HexPaneModel.make(baseAddress: Address(0x1000), memorySpace: .virtual, capabilities: [], isPaused: false, inspectorLabel: "")
        XCTAssertFalse(none.showsMemorySpacePicker)
        XCTAssertFalse(none.showsPatchButton)
        XCTAssertFalse(none.canPatch)
        XCTAssertEqual(none.baseAddressText, Address(0x1000).shortHex)
        XCTAssertEqual(none.byteCountText, "256 B")
        XCTAssertEqual(HexPaneModel.make(baseAddress: Address(0x1000), byteCount: 4096, memorySpace: .virtual,
                                         capabilities: [], isPaused: false, inspectorLabel: "").byteCountText, "4 KiB")

        let all = HexPaneModel.make(baseAddress: Address(0x1000), memorySpace: .virtual,
                                    capabilities: [.physicalMemoryRead, .memoryWrite], isPaused: true, inspectorLabel: "0x1010")
        XCTAssertTrue(all.showsMemorySpacePicker)
        XCTAssertTrue(all.showsPatchButton)
        XCTAssertTrue(all.canPatch)
        XCTAssertEqual(all.defaultPatchAddress, "0x1010")
        XCTAssertEqual(all.memorySpacePicker?.options.map(\.title), ["Virtual", "Physical"])
        XCTAssertEqual(all.memorySpacePicker?.selectedID, MemorySpace.virtual.rawValue)
        XCTAssertEqual(all.memorySpacePicker?.action(for: "Physical"), .setMemorySpace(.physical))
    }

    func testMakeBuildsGridFromSearchState() {
        let chunk = MemoryChunk(address: Address(0x1000), bytes: Data("abab".utf8))
        let model = HexPaneModel.make(baseAddress: Address(0x1000), memorySpace: .virtual, capabilities: [], isPaused: true,
                                      inspectorLabel: "", searchQuery: HexSearchQuery(text: "ab"), searchMatches: [0, 2],
                                      searchIndex: 1, chunk: chunk, selectedOffset: 0, architecture: .x86_64)
        XCTAssertEqual(model.grid.byteCount, 4)
        XCTAssertEqual(model.grid.addressWidth, TargetArchitecture.x86_64.hexAddressWidth)
        XCTAssertEqual(model.grid.revealTarget?.matchOffset, 2)
        XCTAssertEqual(model.grid.row(at: 0).bytes.map(\.search), [.match, .match, .current, .current])
        XCTAssertTrue(model.grid.row(at: 0).bytes[0].isSelected)
    }

    @MainActor
    func testPaneActionsParseAndRouteThroughStore() {
        let store = DebugStore(registry: BackendRegistry(), defaults: UserDefaults(suiteName: "archer-tests-\(UUID().uuidString)")!)
        store.memory.hexChunk = MemoryChunk(address: Address(0x4000), bytes: Data(0..<16))

        store.handle(HexPaneAction.grid(.selectByte(offset: 2)))
        XCTAssertEqual(store.memory.hexSelectedOffset, 2)
        XCTAssertEqual(store.memory.inspectorBytes, Data(2..<10))
        XCTAssertEqual(store.memory.inspectorLabel, Address(0x4002).shortHex)

        store.handle(HexPaneAction.grid(.selectByte(offset: 99)))   // outside the chunk: ignored
        XCTAssertEqual(store.memory.hexSelectedOffset, 2)

        store.handle(HexPaneAction.navigate(input: "$sp + 8"))      // not an address: locks the expression
        XCTAssertEqual(store.memory.hexLockExpression, "$sp + 8")
        XCTAssertNil(store.memory.hexSelectedOffset, "navigating clears the selection")

        store.handle(HexPaneAction.navigate(input: "0x5000"))
        XCTAssertEqual(store.memory.hexBaseAddress, Address(0x5000))
        XCTAssertEqual(store.memory.hexLockExpression, "")
    }
}
