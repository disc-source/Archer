import XCTest
import DebuggerCore
@testable import BackendGDBMI3

final class GDBSymbolTableTests: XCTestCase {
    private let msymbols = """
    Object file /home/dev/os/build/kernel.elf:

    [ 0] T 0xffff800000100000 _start section .text  boot.S
    [ 1] t 0xffff800000100080 early_uart section .text
    [ 2] T 0xffff800000102400 mmu_map_range section .text  mmu.c
    [ 3] A 0x0000000000000400 STACK_SIZE
    [ 4] D 0xffff800000130000 kernel_version section .data
    [ 5] b 0xffff8000001f0000 boot_stack section .bss
    [ 6] T 0xffff800000102448 operator new(unsigned long) section .text

    Object file /lib/libfoo.so:

    [ 0] W 0x0000000000004000 weak_hook section .text
    """

    func testParsesKindsScopeSectionsAndModules() {
        let symbols = GDBSymbolTable.parseMaintMsymbols(msymbols)
        XCTAssertEqual(symbols.map(\.name), [
            "_start", "early_uart", "mmu_map_range", "kernel_version", "boot_stack", "operator new(unsigned long)", "weak_hook",
        ], "absolute symbols are skipped; names may contain spaces")
        let byName = Dictionary(uniqueKeysWithValues: symbols.map { ($0.name, $0) })
        XCTAssertEqual(byName["_start"]?.kind, .function)
        XCTAssertEqual(byName["_start"]?.isGlobal, true)
        XCTAssertEqual(byName["early_uart"]?.isGlobal, false)
        XCTAssertEqual(byName["kernel_version"]?.kind, .variable)
        XCTAssertEqual(byName["boot_stack"]?.section, ".bss")
        XCTAssertEqual(byName["boot_stack"]?.isGlobal, false)
        XCTAssertEqual(byName["mmu_map_range"]?.address, Address(0xffff_8000_0010_2400))
        XCTAssertEqual(byName["mmu_map_range"]?.section, ".text")
        XCTAssertEqual(byName["mmu_map_range"]?.module, "kernel.elf")
        XCTAssertEqual(byName["weak_hook"]?.module, "libfoo.so")
        XCTAssertEqual(byName["weak_hook"]?.kind, .function)
    }

    func testEstimatesFunctionSizesWithinModuleAndSection() {
        let byName = Dictionary(uniqueKeysWithValues: GDBSymbolTable.parseMaintMsymbols(msymbols).map { ($0.name, $0) })
        XCTAssertEqual(byName["_start"]?.size, 0x80)
        XCTAssertEqual(byName["early_uart"]?.size, 0x2380)
        XCTAssertEqual(byName["mmu_map_range"]?.size, 0x48)
        XCTAssertNil(byName["operator new(unsigned long)"]?.size, "last in its section")
        XCTAssertNil(byName["weak_hook"]?.size, "other modules don't bound it")
        XCTAssertNil(byName["boot_stack"]?.size, "variables are not estimated")
    }

    func testIgnoresUnrelatedLines() {
        XCTAssertTrue(GDBSymbolTable.parseMaintMsymbols("No symbol table is loaded.\n[ x ] garbage\n").isEmpty)
    }

    func testMergesDebugLocationsByNameAndKind() throws {
        let record = MI3Parser().parseLine(
            #"^done,symbols={debug=[{filename="mmu.c",fullname="/src/mmu.c",symbols=[{line="10",name="mmu_map_range",type="void (void)",description="void mmu_map_range(void);"}]},{filename="other.c",fullname="/src/other.c",symbols=[{line="99",name="mmu_map_range"}]}],nondebug=[{address="0x1",name="x"}]}"#
        )
        guard case .result(_, _, let results) = record else { return XCTFail("not a result record: \(record)") }
        let functions = GDBSymbolTable.parseDebugLocations(results)
        XCTAssertEqual(functions["mmu_map_range"]?.file, "/src/mmu.c", "first location wins")
        XCTAssertEqual(functions["mmu_map_range"]?.line, 10)

        let symbols = GDBSymbolTable.parseMaintMsymbols(msymbols)
        let merged = GDBSymbolTable.mergeDebugLocations(
            functions: functions, variables: ["boot_stack": (file: "/src/boot.c", line: 3)], into: symbols)
        let byName = Dictionary(uniqueKeysWithValues: merged.map { ($0.name, $0) })
        XCTAssertEqual(byName["mmu_map_range"]?.file, "/src/mmu.c")
        XCTAssertEqual(byName["mmu_map_range"]?.size, 0x48, "merging keeps the size")
        XCTAssertEqual(byName["boot_stack"]?.line, 3)
        XCTAssertNil(byName["_start"]?.file)
        XCTAssertTrue(GDBSymbolTable.parseDebugLocations([:]).isEmpty)
    }
}
