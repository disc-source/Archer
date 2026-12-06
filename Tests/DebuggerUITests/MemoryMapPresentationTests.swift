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
        XCTAssertEqual(row.end, Address(0x2000))
        XCTAssertEqual(row.section, DisassemblySection(name: ".text", start: Address(0x1000), end: Address(0x2000)))
    }

    func testDataRegionWithoutPhysicalBase() {
        let row = MemoryRegionRowModel(region: MemoryRegion(
            start: Address(0x3000), end: Address(0x4000), permissions: [.read, .write], name: ".data"))
        XCTAssertEqual(row.permissionsBadge, "RW-")
        XCTAssertFalse(row.isExecutable)
        XCTAssertNil(row.physicalText)
        XCTAssertNil(row.section, "only executable regions offer Disasm")
    }

    func testSectionRangeIsHalfOpen() {
        let section = DisassemblySection(name: ".text", start: Address(0x1000), end: Address(0x2000))
        XCTAssertTrue(section.contains(Address(0x1000)))
        XCTAssertTrue(section.contains(Address(0x1fff)))
        XCTAssertFalse(section.contains(Address(0x2000)))
        XCTAssertFalse(section.contains(Address(0xfff)))
        XCTAssertEqual(section.rangeText, "\(Address(0x1000).shortHex) – \(Address(0x2000).shortHex)")
    }

    func testMakePreservesOrder() {
        let model = MemoryMapPanelModel.make(regions: [
            MemoryRegion(start: Address(0x2000), end: Address(0x3000), permissions: [.read], name: "b"),
            MemoryRegion(start: Address(0x1000), end: Address(0x2000), permissions: [.read], name: "a")
        ])
        XCTAssertEqual(model.rows.map(\.name), ["b", "a"])
        XCTAssertTrue(MemoryMapPanelModel.empty.rows.isEmpty)
    }

    // MARK: - Range draft

    private func draft(_ kind: MemoryRangeKind, start: UInt64 = 0x1000, end: UInt64 = 0x11000) -> MemoryRangeDraft {
        MemoryRangeDraft(kind: kind, regionName: ".text", regionStart: Address(start), regionEnd: Address(end))
    }

    func testDraftDefaultsToKindLengthClampedToRegion() {
        let hex = draft(.hex)
        XCTAssertEqual(hex.parsedStart, Address(0x1000))
        XCTAssertEqual(hex.parsedEnd, Address(0x1100))
        XCTAssertEqual(hex.action, .showHex(address: Address(0x1000), count: 256))

        let disasm = draft(.disassembly)
        XCTAssertEqual(disasm.parsedEnd, Address(0x5000))
        XCTAssertEqual(disasm.action, .disassembleSection(DisassemblySection(name: ".text", start: Address(0x1000), end: Address(0x5000))))

        let small = draft(.disassembly, start: 0x1000, end: 0x1040)
        XCTAssertEqual(small.parsedEnd, Address(0x1040), "default is clamped to the region end")
        XCTAssertEqual(MemoryRangeDraft(kind: .hex, row: MemoryRegionRowModel(region: MemoryRegion(
            start: Address(0x1000), end: Address(0x1010), permissions: [.read], name: "tiny"))).parsedEnd, Address(0x1010))
    }

    func testDraftValidation() {
        var d = draft(.hex)
        d.startText = "zz"
        XCTAssertEqual(d.validationMessage, "Start is not a hex address")
        XCTAssertNil(d.action)
        d.startText = "0x1000"; d.endText = ""
        XCTAssertEqual(d.validationMessage, "End is not a hex address")
        d.startText = "0xfff"; d.endText = "0x1100"
        XCTAssertNotNil(d.validationMessage, "before the region")
        d.startText = "0x1000"; d.endText = "0x11001"
        XCTAssertNotNil(d.validationMessage, "past the region end")
        d.startText = "0x1100"; d.endText = "0x1100"
        XCTAssertEqual(d.validationMessage, "End must be after start")
        d.startText = "0x1000"; d.endText = "0x11000"
        XCTAssertTrue(d.isValid, "exactly 64 KiB is allowed")
        XCTAssertEqual(d.lengthText, "64 KiB (65536 bytes)")

        var wide = draft(.hex, start: 0x1000, end: 0x20000)
        wide.endText = "0x11001"
        XCTAssertEqual(wide.validationMessage, "At most 64 KiB at a time", "hex reads are capped")
        XCTAssertNil(wide.action)

        var big = draft(.disassembly, start: 0x1000, end: 0x1_0000_1000)
        big.endText = "0x100001000"
        XCTAssertTrue(big.isValid, "disassembly ranges are not capped")
    }

    func testApplyLengthAndWholeRegion() {
        var d = draft(.hex)
        d.startText = "0x10f00"
        d.applyLength(4096)
        XCTAssertEqual(d.parsedStart, Address(0x10f00))
        XCTAssertEqual(d.parsedEnd, Address(0x11000), "clamped to the region end")

        d.startText = "garbage"
        d.applyLength(256)
        XCTAssertEqual(d.parsedStart, Address(0x1000), "falls back to the region start")
        XCTAssertEqual(d.parsedEnd, Address(0x1100))

        XCTAssertTrue(d.wholeRegionFits)
        d.selectWholeRegion()
        XCTAssertEqual(d.parsedEnd, Address(0x11000), "64 KiB region fits the 64 KiB cap exactly")

        var large = draft(.hex, start: 0x1000, end: 0x100000)
        XCTAssertFalse(large.wholeRegionFits)
        large.selectWholeRegion()
        XCTAssertEqual(large.parsedEnd, Address(0x11000), "capped at 64 KiB from the start")
        XCTAssertTrue(large.isValid)

        var disasm = draft(.disassembly, start: 0x1000, end: 0x100000)
        XCTAssertTrue(disasm.wholeRegionFits)
        disasm.selectWholeRegion()
        XCTAssertEqual(disasm.parsedEnd, Address(0x100000))
    }

    func testEndClampHandlesOverflow() {
        XCTAssertEqual(MemoryRangeDraft.end(from: Address(UInt64.max - 4), length: 64, limit: Address(UInt64.max)), Address(UInt64.max))
    }

    func testFractions() {
        var d = draft(.disassembly, start: 0x1000, end: 0x2000)
        d.startText = "0x1400"; d.endText = "0x1800"
        let f = d.fractions
        XCTAssertEqual(f?.lead, 0.25)
        XCTAssertEqual(f?.span, 0.25)
        d.endText = "0x1400"
        XCTAssertNil(d.fractions)
    }

    func testSizeText() {
        XCTAssertEqual(MemoryRangeDraft.sizeText(0), "0 B")
        XCTAssertEqual(MemoryRangeDraft.sizeText(256), "256 B")
        XCTAssertEqual(MemoryRangeDraft.sizeText(4096), "4 KiB")
        XCTAssertEqual(MemoryRangeDraft.sizeText(1536), "1.5 KiB")
        XCTAssertEqual(MemoryRangeDraft.sizeText(1024 * 1024), "1 MiB")
    }

    // MARK: - Address search

    private let searchRows = MemoryMapPanelModel.make(regions: [
        MemoryRegion(start: Address(0x1000), end: Address(0x9000), permissions: [.read, .execute], name: "kernel"),
        MemoryRegion(start: Address(0x1000), end: Address(0x2000), permissions: [.read, .execute], name: ".text"),
        MemoryRegion(start: Address(0x9000), end: Address(0xa000), permissions: [.read, .write], name: ".data")
    ]).rows

    func testSearchEmptyAndInvalid() {
        XCTAssertEqual(MemoryMapSearchResult.search("", in: searchRows), .empty)
        XCTAssertEqual(MemoryMapSearchResult.search("   ", in: searchRows), .empty)
        XCTAssertNil(MemoryMapSearchResult.empty.statusText)
        let invalid = MemoryMapSearchResult.search("main+4", in: searchRows)
        XCTAssertEqual(invalid, .invalid)
        XCTAssertTrue(invalid.isFailure)
        XCTAssertTrue(invalid.matchedRowIDs.isEmpty)
    }

    func testSearchRangeCheckIsHalfOpenAndReturnsEveryContainingRow() {
        let overlap = MemoryMapSearchResult.search("0x1800", in: searchRows)
        XCTAssertEqual(overlap, .matches(Address(0x1800), rowIDs: [searchRows[0].id, searchRows[1].id]))
        XCTAssertEqual(overlap.firstMatchID, searchRows[0].id)
        XCTAssertEqual(overlap.statusText, "2 regions")
        XCTAssertFalse(overlap.isFailure)

        let boundary = MemoryMapSearchResult.search("9000", in: searchRows)    // end exclusive, start inclusive
        XCTAssertEqual(boundary.matchedRowIDs, [searchRows[2].id])
        XCTAssertEqual(boundary.statusText, "1 region")

        let miss = MemoryMapSearchResult.search("0xa000", in: searchRows)
        XCTAssertEqual(miss, .noMatch(Address(0xa000)))
        XCTAssertEqual(miss.statusText, "No region contains \(Address(0xa000).shortHex)")
        XCTAssertNil(miss.firstMatchID)
    }

    func testSearchAcceptsDebuggerSpellings() {
        XCTAssertEqual(MemoryMapSearchResult.search(" 0x0000`1800 ", in: searchRows).firstMatchID, searchRows[0].id)
        XCTAssertEqual(MemoryMapSearchResult.search("0x0000_9800", in: searchRows).firstMatchID, searchRows[2].id)
    }
}
