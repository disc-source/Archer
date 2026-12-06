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
    }
}
