import XCTest
import DebuggerCore
@testable import DebuggerUI

final class StackViewPresentationTests: XCTestCase {
    private func words(_ values: [UInt64], width: Int) -> Data {
        var data = Data()
        for v in values {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 8).prefix(width))
        }
        return data
    }

    func testUnavailableWhenNoChunk() {
        let model = StackViewPanelModel.make(chunk: nil, stackPointer: nil, architecture: .x86_64)
        XCTAssertNil(model.slots)
        XCTAssertNil(model.stackPointerText)
        XCTAssertEqual(model.title, "Dynamic Stack (\(TargetArchitecture.x86_64.stackPointerRegister.uppercased()))")
    }

    func testSlotsX86_64() {
        let base = Address(0x7fff_0000)
        let chunk = MemoryChunk(address: base, bytes: words([0x7fff_1234, 0x2a, 0x1000], width: 8))
        let arch = TargetArchitecture.x86_64
        let model = StackViewPanelModel.make(chunk: chunk, stackPointer: base, architecture: arch)
        let slots = try! XCTUnwrap(model.slots)

        XCTAssertEqual(slots.map(\.offsetLabel), ["SP→", "+08", "+10"])
        XCTAssertEqual(slots.map(\.isStackPointer), [true, false, false])
        XCTAssertEqual(slots[1].addressText, base.adding(8).formattedHex(width: arch.hexAddressWidth))
        XCTAssertEqual(slots[0].valueText, Address(0x7fff_1234).formattedHex(width: arch.hexAddressWidth))
        XCTAssertEqual(slots.map(\.followAddress), [Address(0x7fff_1234), nil, Address(0x1000)])
        XCTAssertEqual(model.stackPointerText, base.formattedHex(width: arch.hexAddressWidth))
    }

    func testSlotsUsePointerWidthAndDropPartialWord() {
        // 3 x 4-byte words + 2 trailing bytes on a 32-bit target.
        var bytes = words([0x1111_2222, 0x10, 0x3333_4444], width: 4)
        bytes.append(contentsOf: [0xAA, 0xBB])
        let model = StackViewPanelModel.make(
            chunk: MemoryChunk(address: Address(0x8000), bytes: bytes),
            stackPointer: nil,
            architecture: .x86_32
        )
        let slots = try! XCTUnwrap(model.slots)
        XCTAssertEqual(slots.map(\.offsetLabel), ["SP→", "+04", "+08"])
        XCTAssertEqual(slots[2].followAddress, Address(0x3333_4444))
    }

    func testReadWordLEOnSlicedData() {
        let full = Data([0xFF, 0x01, 0x02, 0x03, 0x04])
        let slice = full.dropFirst()  // startIndex == 1
        XCTAssertEqual(StackViewPanelModel.readWordLE(slice, offset: 0, width: 4), 0x0403_0201)
        XCTAssertEqual(StackViewPanelModel.readWordLE(slice, offset: 2, width: 4), 0x0403)
    }
}
