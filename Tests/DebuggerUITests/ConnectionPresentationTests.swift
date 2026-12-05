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

    func testSelectingBackendPicksASupportedTransport() {
        let mock = TargetConnectionConfig(backendID: "mock", transport: .mockFixture)
        XCTAssertEqual(ConnectionConfigEditor.selectingBackend("lldb-dap", in: mock).transport, .localProcess)
        let gdb = ConnectionConfigEditor.selectingBackend("gdb-mi3", in: mock)
        XCTAssertEqual(gdb.transport, .remoteTCP)
        XCTAssertEqual(ConnectionConfigEditor.selectingBackend("gdb-mi3", in: ConnectionConfigEditor.selectingBackend("lldb-dap", in: mock)).transport, .remoteTCP)

        var ssh = gdb
        ssh.transport = .sshRemote
        XCTAssertEqual(ConnectionConfigEditor.selectingBackend("gdb-mi3", in: ssh).transport, .sshRemote)   // kept
        XCTAssertEqual(ConnectionConfigEditor.selectingBackend("mock", in: ssh).transport, .mockFixture)
    }

    func testSettingsSectionPerBackend() {
        func section(_ id: String) -> ConnectionSettingsSection {
            ConnectionFormModel.make(descriptors: [], config: TargetConnectionConfig(backendID: id), testResult: nil).section
        }
        XCTAssertEqual(section("mock"), .mockFixture)
        XCTAssertEqual(section("gdb-mi3"), .gdb)
        XCTAssertEqual(section("lldb-dap"), .lldb)
        XCTAssertEqual(section("other"), .none)

        let lldb = ConnectionFormModel.make(descriptors: [], config: TargetConnectionConfig(backendID: "lldb-dap"), testResult: nil)
        XCTAssertNil(lldb.gdb)
        XCTAssertFalse(lldb.showsFixturePicker)
    }

    func testGDBSettings() {
        var config = TargetConnectionConfig(backendID: "gdb-mi3", transport: .remoteTCP, architecture: .aarch64)
        var gdb = GDBSettingsModel(config: config)
        XCTAssertEqual(gdb.transports, [.remoteTCP, .sshRemote])
        XCTAssertFalse(gdb.showsSSHTarget)
        XCTAssertFalse(gdb.showsSyntaxPicker)
        XCTAssertTrue(gdb.architectures.contains(.unknown))

        config.transport = .sshRemote
        config.architecture = .x86_16
        gdb = GDBSettingsModel(config: config)
        XCTAssertTrue(gdb.showsSSHTarget)
        XCTAssertTrue(gdb.showsSyntaxPicker)
        XCTAssertEqual(ConnectionFormModel.make(descriptors: [], config: config, testResult: nil).gdb, gdb)
    }

    func testBackendIcons() {
        XCTAssertEqual(BackendCardModel.iconName(forBackend: "mock"), "testtube.2")
        XCTAssertEqual(BackendCardModel.iconName(forBackend: "lldb-dap"), "apple.terminal")
        XCTAssertEqual(BackendCardModel.iconName(forBackend: "gdb-mi3"), "network")
    }

    func testConfigDecodesOlderSavedConfigWithDefaults() throws {
        // A config saved while only the mock backend existed has none of the GDB / LLDB fields.
        let json = #"{"backendID":"mock","transport":"Mock Kernel Fixture","workingDirectory":"","architecture":"aarch64","disassemblySyntax":"intel","fixtureID":"x86_64-kernel-paging"}"#
        let decoded = try JSONDecoder().decode(TargetConnectionConfig.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.fixtureID, "x86_64-kernel-paging")
        XCTAssertEqual(decoded.host, "127.0.0.1")
        XCTAssertEqual(decoded.port, 1234)
        XCTAssertTrue(decoded.stopOnEntry)
        XCTAssertFalse(decoded.useExtendedRemote)
        XCTAssertNil(decoded.symbolTextOffset)

        var gdb = TargetConnectionConfig(backendID: "gdb-mi3", transport: .sshRemote, host: "10.0.0.2", port: 2331, sshTarget: "me@vm")
        gdb.symbolTextOffset = Address(0x8000)
        let roundTrip = try JSONDecoder().decode(TargetConnectionConfig.self, from: JSONEncoder().encode(gdb))
        XCTAssertEqual(roundTrip, gdb)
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
