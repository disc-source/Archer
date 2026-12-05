import XCTest
import DebuggerCore
@testable import DebuggerUI

final class MemoryMapPresentationTests: XCTestCase {
    func testExecutableRegionWithPhysicalBase() {
        let region = MemoryRegion(start: Address(0x1000), end: Address(0x2000),
                                  permissions: [.read, .execute], name: ".text", physicalBase: Address(0x4000))
        let row = MemoryRegionRowModel(region: region)
        XCTAssertEqual(row.id, region.id)
        XCTAssertEqual(row.permissionsBadge, "R-X")
        XCTAssertTrue(row.isExecutable)
        XCTAssertEqual(row.rangeText, "\(Address(0x1000).shortHex) – \(Address(0x2000).shortHex)")
        XCTAssertEqual(row.name, ".text")
        XCTAssertEqual(row.physicalText, "phys: \(Address(0x4000).shortHex)")
        XCTAssertEqual(row.start, Address(0x1000))
    }

    func testDataRegionWithoutPhysicalBase() {
        let row = MemoryRegionRowModel(region: MemoryRegion(
            start: Address(0x3000), end: Address(0x4000), permissions: [.read, .write], name: ".data"))
        XCTAssertEqual(row.permissionsBadge, "RW-")
        XCTAssertFalse(row.isExecutable)
        XCTAssertNil(row.physicalText)
    }

    func testMakePreservesOrder() {
        let model = MemoryMapPanelModel.make(regions: [
            MemoryRegion(start: Address(0x2000), end: Address(0x3000), permissions: [.read], name: "b"),
            MemoryRegion(start: Address(0x1000), end: Address(0x2000), permissions: [.read], name: "a")
        ])
        XCTAssertEqual(model.rows.map(\.name), ["b", "a"])
        XCTAssertTrue(MemoryMapPanelModel.empty.rows.isEmpty)
    }
}
