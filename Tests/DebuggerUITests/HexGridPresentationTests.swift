import XCTest
import DebuggerCore
@testable import DebuggerUI

final class HexGridPresentationTests: XCTestCase {
    func testMakeUsesArchitectureAddressWidth() {
        let model = HexGridViewModel.make(chunk: nil, changedOffsets: [3], architecture: .x86_32)
        XCTAssertEqual(model.byteCount, 0)
        XCTAssertEqual(model.rowCount, 0)
        XCTAssertEqual(model.emptyText, "No memory loaded")
        XCTAssertEqual(model.addressWidth, TargetArchitecture.x86_32.hexAddressWidth)
    }

    func testRowsDescribeEveryByte() {
        let bytes = Data([0x41, 0x00, 0x7f, 0x20] + Array(repeating: 0x90, count: 14))   // 18 bytes: two rows
        let chunk = MemoryChunk(address: Address(0x1000), bytes: bytes, unreadableOffsets: [3])
        let model = HexGridViewModel.make(chunk: chunk, changedOffsets: [2], architecture: .x86_32, selectedOffset: 1)
        XCTAssertNil(model.emptyText)
        XCTAssertEqual(model.rowCount, 2)

        let first = model.row(at: 0)
        XCTAssertEqual(first.addressText, Address(0x1000).formattedHex(width: TargetArchitecture.x86_32.hexAddressWidth, prefix: true))
        XCTAssertEqual(first.bytes.count, 16)
        XCTAssertEqual(first.bytes[0], HexByteViewModel(hex: "41", ascii: "A", isUnreadable: false, isZero: false, isPrintable: true,
                                                        isChanged: false, isSelected: false, search: .none))
        XCTAssertTrue(first.bytes[1].isZero)
        XCTAssertEqual(first.bytes[1].ascii, ".")
        XCTAssertTrue(first.bytes[1].isSelected)                     // the 8-byte selection starts at 1
        XCTAssertTrue(first.bytes[8].isSelected)
        XCTAssertFalse(first.bytes[9].isSelected)
        XCTAssertTrue(first.bytes[2].isChanged)
        XCTAssertFalse(first.bytes[2].isPrintable)
        XCTAssertEqual(first.bytes[3].hex, "??")                     // unreadable
        XCTAssertEqual(first.bytes[3].ascii, "")
        XCTAssertFalse(first.bytes[3].isPrintable)

        let second = model.row(at: 1)
        XCTAssertEqual(second.bytes.count, 2)
        XCTAssertEqual(second.addressText, Address(0x1010).formattedHex(width: TargetArchitecture.x86_32.hexAddressWidth, prefix: true))
        XCTAssertEqual(model.row(at: 2).bytes, [])
    }

    func testRowsWorkOnSlicedData() {
        let chunk = MemoryChunk(address: Address(0x2000), bytes: Data(0..<20).dropFirst(4))
        XCTAssertEqual(HexGridViewModel(chunk: chunk).row(at: 0).bytes.first?.hex, "04")
    }

    func testLayoutColumnsAndHalfGap() {
        let layout = HexGridLayout(addressWidth: 16)
        XCTAssertEqual(layout.hexStartX, 20 * 7.5 + 12)
        XCTAssertEqual(layout.byteX(col: 1) - layout.byteX(col: 0), 24)
        XCTAssertEqual(layout.byteX(col: 8) - layout.byteX(col: 7), 34)       // 10pt gap between halves
        XCTAssertEqual(layout.asciiStartX, layout.byteX(col: 15) + 34)
        XCTAssertEqual(layout.asciiX(col: 2), layout.asciiStartX + 16.4)
    }

    func testRowCount() {
        XCTAssertEqual(HexGridLayout.rowCount(byteCount: 0), 0)
        XCTAssertEqual(HexGridLayout.rowCount(byteCount: 16), 1)
        XCTAssertEqual(HexGridLayout.rowCount(byteCount: 17), 2)
    }

    func testHitTesting() {
        let layout = HexGridLayout(addressWidth: 16)
        let y1 = HexGridLayout.rowHeight * 1.5   // second row
        XCTAssertEqual(layout.column(atX: layout.byteX(col: 9) + 5), 9)
        XCTAssertEqual(layout.column(atX: 5), 0)                          // address area falls back to col 0
        XCTAssertEqual(layout.offset(atX: layout.byteX(col: 3), y: y1, byteCount: 64), 19)
        XCTAssertNil(layout.offset(atX: layout.byteX(col: 3), y: y1, byteCount: 19))   // past the end
        // Truncation toward zero (matching the original hit test): just above row 0 still hits row 0.
        XCTAssertEqual(layout.offset(atX: layout.byteX(col: 3), y: -1, byteCount: 64), 3)
        XCTAssertNil(layout.offset(atX: layout.byteX(col: 3), y: -HexGridLayout.rowHeight - 1, byteCount: 64))
    }

    func testSelectionWindow() {
        XCTAssertTrue(HexGridSelection.contains(10, selectedOffset: 10))
        XCTAssertTrue(HexGridSelection.contains(17, selectedOffset: 10))
        XCTAssertFalse(HexGridSelection.contains(18, selectedOffset: 10))
        XCTAssertFalse(HexGridSelection.contains(9, selectedOffset: 10))
        XCTAssertFalse(HexGridSelection.contains(0, selectedOffset: nil))
    }

    func testInspectionBytesAndLabel() throws {
        let chunk = MemoryChunk(address: Address(0x1000), bytes: Data(0..<12))
        let full = try XCTUnwrap(HexGridSelection.inspection(of: chunk, at: 2))
        XCTAssertEqual(full.bytes, Data(2..<10))
        XCTAssertEqual(full.label, Address(0x1002).shortHex)

        let tail = try XCTUnwrap(HexGridSelection.inspection(of: chunk, at: 9))
        XCTAssertEqual(tail.bytes, Data([9, 10, 11]))                     // clipped at the end
        XCTAssertNil(HexGridSelection.inspection(of: chunk, at: 12))

        // Works on sliced Data whose startIndex is not 0.
        let sliced = MemoryChunk(address: Address(0x2000), bytes: Data(0..<20).dropFirst(4))
        XCTAssertEqual(HexGridSelection.inspection(of: sliced, at: 0)?.bytes, Data(4..<12))
    }

    func testByteCells() {
        XCTAssertEqual(HexByteCell.hex(0x0a), "0a")
        XCTAssertEqual(HexByteCell.hex(0xff), "ff")
        XCTAssertEqual(HexByteCell.ascii(0x41), "A")
        XCTAssertEqual(HexByteCell.ascii(0x20), " ")
        XCTAssertEqual(HexByteCell.ascii(0x7f), ".")
        XCTAssertEqual(HexByteCell.ascii(0x00), ".")
        XCTAssertFalse(HexByteCell.isPrintable(31))
    }
}
