import XCTest
import DebuggerCore
@testable import DebuggerUI

final class SymbolsPresentationTests: XCTestCase {
    private let start = SymbolInfo(name: "_start", kind: .function, address: Address(0x1000), size: 0x40,
                                   section: ".text", module: "kernel.elf")
    private let mmu = SymbolInfo(name: "mmu_map_range", kind: .function, address: Address(0x2000), size: 0x48,
                                 section: ".text", module: "kernel.elf", file: "/src/kernel/mmu.c", line: 10)
    private let unsized = SymbolInfo(name: "trampoline", kind: .function, address: Address(0x3000))
    private let stack = SymbolInfo(name: "boot_stack", kind: .variable, address: Address(0x8000), size: 0x10000,
                                   isGlobal: false, section: ".bss", module: "kernel.elf")

    private var rows: [SymbolRowModel] { [start, mmu, unsized, stack].map(SymbolRowModel.init(symbol:)) }

    // MARK: - Rows

    func testFunctionRowWithDebugLocation() {
        let row = SymbolRowModel(symbol: mmu)
        XCTAssertEqual(row.id, mmu.id)
        XCTAssertEqual(row.kindBadge, "F")
        XCTAssertEqual(row.addressText, "0x2000")
        XCTAssertEqual(row.sizeText, "72 B")
        XCTAssertEqual(row.locationText, "mmu.c:10")
        XCTAssertEqual(row.primaryAction, .disassemble(name: "mmu_map_range", start: Address(0x2000), size: 0x48))
        XCTAssertEqual(row.openSourceAction, .openSource(path: "/src/kernel/mmu.c", line: 10))
    }

    func testVariableRowWithoutDebugLocation() {
        let row = SymbolRowModel(symbol: stack)
        XCTAssertEqual(row.kindBadge, "V")
        XCTAssertEqual(row.sizeText, "64 KiB")
        XCTAssertEqual(row.locationText, ".bss · kernel.elf")
        XCTAssertFalse(row.isGlobal)
        XCTAssertNil(row.openSourceAction)
        XCTAssertEqual(row.primaryAction, .showHex(address: Address(0x8000), count: 64 * 1024))
    }

    func testUnsizedRow() {
        let row = SymbolRowModel(symbol: unsized)
        XCTAssertEqual(row.sizeText, "—")
        XCTAssertEqual(row.locationText, "")
        XCTAssertFalse(row.contains(Address(0x3000)))
        XCTAssertEqual(row.showHexAction, .showHex(address: Address(0x3000), count: 256), "hex count has a 256 B floor")
    }

    func testContainsIsHalfOpen() {
        let row = SymbolRowModel(symbol: mmu)
        XCTAssertTrue(row.contains(Address(0x2000)))
        XCTAssertTrue(row.contains(Address(0x2047)))
        XCTAssertFalse(row.contains(Address(0x2048)))
        XCTAssertFalse(row.contains(Address(0x1fff)))
    }

    // MARK: - Model states

    func testMakeStates() {
        XCTAssertEqual(SymbolsPanelModel.make(symbols: [], isStale: true, isLoading: true, loadError: nil).emptyMessage,
                       "Loading symbols…")
        XCTAssertEqual(SymbolsPanelModel.make(symbols: [], isStale: false, isLoading: false, loadError: "boom").emptyMessage,
                       "Could not load symbols: boom")
        XCTAssertEqual(SymbolsPanelModel.make(symbols: [], isStale: true, isLoading: false, loadError: nil).emptyMessage,
                       "Symbols load once the target is paused.")
        XCTAssertNotNil(SymbolsPanelModel.make(symbols: [], isStale: false, isLoading: false, loadError: nil).emptyMessage)

        let loaded = SymbolsPanelModel.make(symbols: [start, mmu], isStale: false, isLoading: false, loadError: "late")
        XCTAssertNil(loaded.emptyMessage)
        XCTAssertEqual(loaded.errorText, "late", "a failed reload keeps the old rows and flags the error")
        XCTAssertEqual(loaded.countText, "2 symbols")
        XCTAssertEqual(SymbolsPanelModel.countText(1), "1 symbol")
        XCTAssertEqual(SymbolsPanelModel.countText(12345), "12,345 symbols")
    }

    // MARK: - Search

    func testEmptyQueryAppliesKindFilterOnly() {
        XCTAssertEqual(SymbolSearchResult.search("  ", kind: .all, in: rows).rows.count, 4)
        XCTAssertEqual(SymbolSearchResult.search("", kind: .functions, in: rows).rows.map(\.name),
                       ["_start", "mmu_map_range", "trampoline"])
        XCTAssertEqual(SymbolSearchResult.search("", kind: .variables, in: rows).rows.map(\.name), ["boot_stack"])
        XCTAssertNil(SymbolSearchResult.search("", kind: .all, in: rows).statusText)
    }

    func testNameSearchIsCaseInsensitiveSubstring() {
        XCTAssertEqual(SymbolSearchResult.search("MAP", kind: .all, in: rows).rows.map(\.name), ["mmu_map_range"])
        XCTAssertEqual(SymbolSearchResult.search("st", kind: .variables, in: rows).rows.map(\.name), ["boot_stack"])
        let none = SymbolSearchResult.search("nope", kind: .all, in: rows)
        XCTAssertTrue(none.rows.isEmpty)
        XCTAssertTrue(none.isFailure)
        // Hex-looking text without 0x is a name search.
        XCTAssertTrue(SymbolSearchResult.search("add", kind: .all, in: rows).rows.isEmpty)
    }

    func testAddressSearchFindsContainingSymbol() {
        let hit = SymbolSearchResult.search("0x201c", kind: .all, in: rows)
        XCTAssertEqual(hit.rows.map(\.name), ["mmu_map_range"])
        XCTAssertEqual(hit.statusText, "mmu_map_range+0x1c")
        XCTAssertFalse(hit.isFailure)
        XCTAssertEqual(SymbolSearchResult.search("0x2000", kind: .all, in: rows).statusText, "mmu_map_range")
        // GDB / LLDB spellings.
        XCTAssertEqual(SymbolSearchResult.search("0x0000`201c", kind: .all, in: rows).statusText, "mmu_map_range+0x1c")
    }

    func testAddressSearchFallsBackToNearestPreceding() {
        let gap = SymbolSearchResult.search("0x2100", kind: .all, in: rows)
        XCTAssertEqual(gap.rows.map(\.name), ["mmu_map_range"])
        XCTAssertEqual(gap.statusText, "Nearest: mmu_map_range+0x100")
        // An unsized symbol has no known end, so it is reported plainly.
        XCTAssertEqual(SymbolSearchResult.search("0x3010", kind: .all, in: rows).statusText, "trampoline+0x10")
    }

    func testAddressSearchFailures() {
        let below = SymbolSearchResult.search("0x10", kind: .all, in: rows)
        XCTAssertTrue(below.rows.isEmpty)
        XCTAssertTrue(below.isFailure)
        XCTAssertEqual(below.statusText, "No symbol at or before 0x10")
        XCTAssertEqual(SymbolSearchResult.search("0xzz", kind: .all, in: rows).statusText, "Not a hex address")
        // The kind filter applies to address lookups too.
        XCTAssertEqual(SymbolSearchResult.search("0x8010", kind: .functions, in: rows).statusText, "trampoline+0x5010")
    }
}
