import XCTest
import DebuggerCore
@testable import DebuggerUI

final class HexGridPresentationTests: XCTestCase {
    func testMakeUsesArchitectureAddressWidth() {
        let model = HexGridModel.make(chunk: nil, changedOffsets: [3], architecture: .x86_32)
        XCTAssertNil(model.chunk)
        XCTAssertEqual(model.changedOffsets, [3])
        XCTAssertEqual(model.addressWidth, TargetArchitecture.x86_32.hexAddressWidth)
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
