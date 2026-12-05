import XCTest
import DebuggerCore
@testable import BackendMock

final class MockConnectionSettingsTests: XCTestCase {
    func testFixtureChoiceSelectsItsArchitecture() {
        let field = MockConnectionSettings.fixture
        let x86 = TargetConnectionConfig().setting(field, to: .string("x86_64-kernel-paging"))
        XCTAssertEqual(x86.architecture, .x86_64)
        XCTAssertEqual(MockConnectionSettings.fixture(in: x86).id, "x86_64-kernel-paging")
        XCTAssertEqual(x86.setting(field, to: .string("aarch64-kernel-boot")).architecture, .aarch64)
    }

    func testChoicesMatchFixtures() {
        guard case .choice(let choices, _) = MockConnectionSettings.fixture.kind else { return XCTFail("not a choice") }
        for choice in choices {
            let fixture = MockKernelFixtures.fixture(id: choice.value)
            XCTAssertEqual(fixture.id, choice.value)
            XCTAssertEqual(choice.implies["architecture"], .string(fixture.architecture.rawValue))
        }
        XCTAssertEqual(MockConnectionSettings.fixture(in: TargetConnectionConfig()).id, "aarch64-kernel-boot")
        XCTAssertEqual(MockBackend.descriptor.connectionFields, MockConnectionSettings.fields)
    }
}
