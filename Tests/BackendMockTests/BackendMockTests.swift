import XCTest
@testable import BackendMock
import DebuggerCore

final class BackendMockTests: XCTestCase {
    func testMockAArch64ConnectStepAndMemoryMutation() async throws {
        let backend = MockBackend()
        let info = try await backend.connect(config: TargetConnectionConfig(
            backendID: "mock",
            transport: .mockFixture,
            architecture: .aarch64,
            fixtureID: "aarch64-kernel-boot"
        ))
        XCTAssertEqual(info.architecture, .aarch64)
        XCTAssertNotNil(info.initialPC)

        let disasm = try await backend.disassemble(
            range: .aroundAddress(info.initialPC!, bytesBefore: 32, bytesAfter: 64),
            mode: .mixedSourceAndAssembly
        )
        XCTAssertFalse(disasm.isEmpty)

        let regsBefore = try await backend.fetchRegisters(threadID: nil, frameIndex: 0)
        try await backend.stepOver(granularity: .instruction)
        let regsAfter = try await backend.fetchRegisters(threadID: nil, frameIndex: 0)

        let changed = DiffEngine.changedRegisters(previous: regsBefore, current: regsAfter)
        XCTAssertTrue(changed.contains("pc"))

        let memOut = try await backend.executeMonitorCommand("info mem")
        XCTAssertTrue(memOut.contains("ffff800000100000"))

        let probe = await backend.testConnection(config: TargetConnectionConfig(
            backendID: "mock",
            transport: .mockFixture,
            fixtureID: "x86_64-kernel-paging"
        ))
        XCTAssertTrue(probe.success)
        XCTAssertTrue(probe.summary.contains("x86-64"))
    }
}
