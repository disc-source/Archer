import XCTest
import DebuggerCore
@testable import DebuggerUI

final class ConnectionPresentationTests: XCTestCase {
    private func descriptor(_ id: String) -> BackendDescriptor {
        BackendDescriptor(id: id, displayName: id.uppercased(), subtitle: "sub \(id)", capabilities: [], factory: { fatalError("unused") })
    }

    func testBackendCards() {
        let cards = BackendCardModel.make(descriptors: [descriptor("mock"), descriptor("gdb")], selectedID: "gdb")
        XCTAssertEqual(cards.map(\.id), ["mock", "gdb"])
        XCTAssertEqual(cards.map(\.isSelected), [false, true])
        XCTAssertEqual(cards.map(\.iconName), ["testtube.2", "network"])
        XCTAssertEqual(cards[1].displayName, "GDB")
        XCTAssertEqual(cards[1].subtitle, "sub gdb")
    }

    func testSelectingBackend() {
        let base = TargetConnectionConfig(backendID: "gdb")
        let mock = ConnectionConfigEditor.selectingBackend("mock", in: base)
        XCTAssertEqual(mock.backendID, "mock")
        XCTAssertEqual(mock.transport, .mockFixture)

        let gdb = ConnectionConfigEditor.selectingBackend("gdb", in: mock)
        XCTAssertEqual(gdb.backendID, "gdb")
        XCTAssertEqual(gdb.fixtureID, mock.fixtureID)        // other fields untouched
    }

    func testSelectingFixtureSetsArchitecture() {
        let x86 = ConnectionConfigEditor.selectingFixture("x86_64-kernel-paging", in: TargetConnectionConfig())
        XCTAssertEqual(x86.fixtureID, "x86_64-kernel-paging")
        XCTAssertEqual(x86.architecture, .x86_64)

        XCTAssertEqual(ConnectionConfigEditor.selectingFixture("aarch64-kernel-boot", in: x86).architecture, .aarch64)
        XCTAssertEqual(ConnectionConfigEditor.selectingFixture("unknown", in: x86).architecture, .aarch64)
    }

    func testFormModelFixturePickerOnlyForMock() {
        let mock = ConnectionFormModel.make(descriptors: [descriptor("mock")], config: TargetConnectionConfig(backendID: "mock"), testResult: nil)
        XCTAssertTrue(mock.showsFixturePicker)
        XCTAssertEqual(mock.fixtureOptions, MockFixtureOption.all)

        let result = ConnectionTestResult(success: true, summary: "OK", checks: [])
        let gdb = ConnectionFormModel.make(descriptors: [descriptor("mock")], config: TargetConnectionConfig(backendID: "gdb"), testResult: result)
        XCTAssertFalse(gdb.showsFixturePicker)
        XCTAssertTrue(gdb.fixtureOptions.isEmpty)
        XCTAssertEqual(gdb.backendID, "gdb")
        XCTAssertEqual(gdb.testResult, result)
    }

    func testControlsPerStatus() {
        let idle = ConnectionControlsModel(status: .disconnected, isTesting: false)
        XCTAssertFalse(idle.isBusy)
        XCTAssertFalse(idle.canDisconnect)
        XCTAssertNil(idle.errorMessage)

        XCTAssertTrue(ConnectionControlsModel(status: .disconnected, isTesting: true).isBusy)

        let connecting = ConnectionControlsModel(status: .connecting, isTesting: false)
        XCTAssertTrue(connecting.isConnecting)
        XCTAssertTrue(connecting.isBusy)

        XCTAssertTrue(ConnectionControlsModel(status: .running, isTesting: false).canDisconnect)
        XCTAssertEqual(ConnectionControlsModel(status: .error("Timed out"), isTesting: false).errorMessage, "Timed out")
    }
}
