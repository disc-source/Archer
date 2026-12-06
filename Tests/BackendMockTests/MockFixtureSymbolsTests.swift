import XCTest
import DebuggerCore
@testable import BackendMock

final class MockFixtureSymbolsTests: XCTestCase {
    func testListedFunctionsAreSizedToTheirInstructions() {
        let symbols = MockKernelFixtures.aarch64KernelBoot.symbols
        let mmu = symbols.first { $0.name == "mmu_map_range" }
        XCTAssertEqual(mmu?.address, Address(0xffff_8000_0010_2400))
        XCTAssertEqual(mmu?.size, 0x48, "last instruction at +0x44, 4 bytes long")
        XCTAssertEqual(mmu?.file, "kernel/arch/aarch64/mmu.c")
        XCTAssertEqual(mmu?.line, 10)
        XCTAssertEqual(symbols.map(\.address), symbols.map(\.address).sorted(), "sorted by address")
        XCTAssertTrue(symbols.contains { $0.kind == .variable })
    }

    func testEveryFixtureHasSymbolsInItsModule() {
        for fixture in [MockKernelFixtures.aarch64KernelBoot, MockKernelFixtures.x86_64KernelPaging] {
            XCTAssertFalse(fixture.symbols.isEmpty, fixture.id)
            XCTAssertEqual(Set(fixture.symbols.compactMap(\.module)).count, 1, fixture.id)
            XCTAssertEqual(Set(fixture.symbols.map(\.id)).count, fixture.symbols.count, "unique ids in \(fixture.id)")
        }
        XCTAssertTrue(MockKernelFixtures.x86_64KernelPaging.symbols.contains { $0.name == "handle_page_fault" })
    }
}
